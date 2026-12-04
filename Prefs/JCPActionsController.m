#import "JCPActionsController.h"
#import "JCPAppPickerController.h"
#import "JCPRegistrationController.h"
#import "JCPApps.h"
#import "JCShared.h"
#import "JCCatalog.h"
#import "JCSettings.h"
#import "JCLicense.h"

// Sections: 0 what's assigned, 1...n the actions by group, last "Run Now".
//
// The free version runs one action. Adding another asks first: use the new one instead (everything else assigned is
// removed), enter a registration code, or buy one.
@implementation JCPActionsController {
	JCItem *_event;
	NSString *_mode;
	UITableView *_tableView;
	NSMutableArray<NSString *> *_assigned;
	NSArray<NSString *> *_groups;
	NSDictionary<NSString *, NSArray<JCItem *> *> *_actionsByGroup;
	NSDictionary<NSString *, NSNumber *> *_availability; // from the last Compatibility Check, if there was one
	BOOL _replacing; // "Use This One Instead": the next action added replaces everything that's assigned
}

- (instancetype)initWithEvent:(JCItem *)event mode:(NSString *)mode {
	if ((self = [super init])) {
		_event = event;
		_mode = [mode copy];
	}
	return self;
}

- (void)loadView {
	_tableView = [[UITableView alloc] initWithFrame:UIScreen.mainScreen.bounds style:UITableViewStyleInsetGrouped];
	_tableView.dataSource = self;
	_tableView.delegate = self;
	self.view = _tableView;
}

- (void)viewDidLoad {
	[super viewDidLoad];
	self.title = _event.title;
	NSArray<JCItem *> *actions = [JCCatalog actions];
	_groups = [JCCatalog groupsOfItems:actions];
	NSMutableDictionary *byGroup = [NSMutableDictionary dictionary];
	for (NSString *group in _groups) byGroup[group] = [JCCatalog items:actions inGroup:group];
	_actionsByGroup = byGroup;
	NSDictionary *report = [JCSettings objectForKey:JCKeyReport];
	NSDictionary *availability = [report isKindOfClass:NSDictionary.class] ? report[@"actions"] : nil;
	_availability = [availability isKindOfClass:NSDictionary.class] ? availability : nil;
}

- (void)viewWillAppear:(BOOL)animated {
	[super viewWillAppear:animated];
	[JCSettings synchronize];
	_assigned = [[JCSettings actionsForEvent:_event.identifier mode:_mode] mutableCopy];
	_replacing = NO; // back from the app list, with or without an app
	[_tableView reloadData];
}

- (NSInteger)runNowSection {
	return _groups.count + 1;
}

- (JCItem *)actionAtIndexPath:(NSIndexPath *)indexPath {
	return _actionsByGroup[_groups[indexPath.section - 1]][indexPath.row];
}

- (void)save {
	[JCSettings setActions:_assigned forEvent:_event.identifier mode:_mode];
	[JCSettings postChanged];
	[_tableView reloadData];
}

- (BOOL)hasRoomForNewAction {
	if (_replacing || [JCLicense isRegistered]) return YES;
	return [JCLicense numberOfActionsIn:[JCSettings assignments]] < JCFreeActionLimit;
}

// Adds an action now if there's room for one more, otherwise asks (see the top of this file).
- (void)whenRoomForNewAction:(void (^)(void))add {
	if ([self hasRoomForNewAction]) {
		add();
		return;
	}
	__weak typeof(self) weakSelf = self;
	[JCPRegistrationController offerFullVersionFrom:self useInstead:^{
		typeof(self) strongSelf = weakSelf;
		if (!strongSelf) return;
		strongSelf->_replacing = YES;
		add();
	}];
}

- (void)addAction:(NSString *)action {
	if (!action.length) return;
	if (![_assigned containsObject:action] && ![self hasRoomForNewAction]) {
		__weak typeof(self) weakSelf = self;
		[self whenRoomForNewAction:^{
			[weakSelf addAction:action];
		}];
		return;
	}
	if (_replacing) {
		_replacing = NO;
		[JCSettings setObject:nil forKey:JCKeyAssignments];
		[_assigned removeAllObjects];
	}
	[_assigned removeObject:action];
	[_assigned addObject:action];
	[self save];
}

- (void)askForTextFor:(JCItem *)item {
	NSString *title = [item.title stringByReplacingOccurrencesOfString:@"…" withString:@""];
	UIAlertController *alert = [UIAlertController alertControllerWithTitle:title message:item.prompt preferredStyle:UIAlertControllerStyleAlert];
	[alert addTextFieldWithConfigurationHandler:^(UITextField *field) {
		field.placeholder = item.placeholder;
		field.autocorrectionType = UITextAutocorrectionTypeNo;
		field.autocapitalizationType = UITextAutocapitalizationTypeNone;
		field.clearButtonMode = UITextFieldViewModeWhileEditing;
		if ([item.identifier isEqualToString:@"url"]) field.keyboardType = UIKeyboardTypeURL;
		if ([item.identifier isEqualToString:@"shortcut"]) field.autocapitalizationType = UITextAutocapitalizationTypeWords;
	}];
	__weak typeof(self) weakSelf = self;
	[alert addAction:[UIAlertAction actionWithTitle:@"Cancel" style:UIAlertActionStyleCancel handler:^(UIAlertAction *action) {
		typeof(self) strongSelf = weakSelf;
		if (strongSelf) strongSelf->_replacing = NO;
	}]];
	__weak UIAlertController *weakAlert = alert;
	[alert addAction:[UIAlertAction actionWithTitle:@"Add" style:UIAlertActionStyleDefault handler:^(UIAlertAction *action) {
		NSString *text = [weakAlert.textFields.firstObject.text stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
		if (text.length) [weakSelf addAction:[JCCatalog actionWithIdentifier:item.identifier parameter:text]];
	}]];
	[self presentViewController:alert animated:YES completion:nil];
}

#pragma mark - Table

- (NSInteger)numberOfSectionsInTableView:(UITableView *)tableView {
	return _groups.count + 2;
}

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
	if (section == 0) return MAX(_assigned.count, (NSUInteger)1);
	if (section == self.runNowSection) return 1;
	return _actionsByGroup[_groups[section - 1]].count;
}

- (NSString *)tableView:(UITableView *)tableView titleForHeaderInSection:(NSInteger)section {
	if (section == 0) return [NSString stringWithFormat:@"%@: %@ · %@", _event.group, _event.title, [JCCatalog titleForMode:_mode]];
	if (section == self.runNowSection) return nil;
	return _groups[section - 1];
}

- (NSString *)tableView:(UITableView *)tableView titleForFooterInSection:(NSInteger)section {
	if (section == 0) {
		NSMutableArray *lines = [NSMutableArray array];
		if (_event.note) [lines addObject:_event.note];
		BOOL registered = [JCLicense isRegistered];
		if (_assigned.count > 1) [lines addObject:@"The actions run in this order. Swipe left on one to remove it."];
		else if (_assigned.count == 1 && registered) [lines addObject:@"Swipe left to remove it, or tap an action below to add more."];
		else if (_assigned.count == 1) [lines addObject:@"Swipe left to remove it. The free version runs one action: tap another below to use it instead."];
		if (!registered && _assigned.count) {
			NSDictionary *running = [JCLicense assignmentsThatRun:[JCSettings assignments] registered:NO];
			NSDictionary *byMode = running[_event.identifier];
			NSArray *runningHere = [byMode isKindOfClass:NSDictionary.class] ? byMode[_mode] : nil;
			if (runningHere.count < _assigned.count) [lines addObject:runningHere.count ? @"Only the first one runs: the free version runs one action." : @"These don't run: the free version runs one action, and it's assigned somewhere else."];
		}
		if (!_assigned.count && ![_mode isEqualToString:JCModeAnywhere]) {
			NSArray *anywhere = [JCSettings actionsForEvent:_event.identifier mode:JCModeAnywhere];
			if (anywhere.count) [lines addObject:@"With nothing here, what's assigned under Anywhere runs."];
		}
		return lines.count ? [lines componentsJoinedByString:@"\n\n"] : nil;
	}
	if (section == self.runNowSection) return @"Runs the actions now, from SpringBoard, the same way the event would.";
	return nil;
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
	UITableViewCell *cell = [tableView dequeueReusableCellWithIdentifier:@"Action"] ?: [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:@"Action"];
	UIListContentConfiguration *content = [UIListContentConfiguration subtitleCellConfiguration];
	content.secondaryTextProperties.color = UIColor.secondaryLabelColor;
	cell.accessoryType = UITableViewCellAccessoryNone;
	cell.selectionStyle = UITableViewCellSelectionStyleDefault;

	if (indexPath.section == 0) {
		if (!_assigned.count) {
			content.text = @"Nothing";
			content.secondaryText = @"Does what iOS normally does";
			content.textProperties.color = UIColor.secondaryLabelColor;
			cell.selectionStyle = UITableViewCellSelectionStyleNone;
		} else {
			NSString *action = _assigned[indexPath.row];
			content.text = [JCPApps titleOfAction:action];
			content.image = [JCPApps iconForAction:action];
			cell.selectionStyle = UITableViewCellSelectionStyleNone;
		}
	} else if (indexPath.section == self.runNowSection) {
		content.text = @"Run Now";
		content.textProperties.color = self.view.tintColor;
	} else {
		JCItem *item = [self actionAtIndexPath:indexPath];
		content.text = item.title;
		if (item.note) content.secondaryText = item.note;
		NSNumber *available = _availability[item.identifier];
		if (available && !available.boolValue) {
			content.secondaryText = @"Didn't work in the last Compatibility Check";
			content.secondaryTextProperties.color = UIColor.systemRedColor;
		}
		if (item.parameter == JCParameterNone) {
			cell.accessoryType = [_assigned containsObject:item.identifier] ? UITableViewCellAccessoryCheckmark : UITableViewCellAccessoryNone;
		} else {
			cell.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
		}
	}
	cell.contentConfiguration = content;
	return cell;
}

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
	[tableView deselectRowAtIndexPath:indexPath animated:YES];
	if (indexPath.section == 0) return;
	if (indexPath.section == self.runNowSection) {
		[JCSettings sendCommand:@{@"type": @"event", @"id": _event.identifier, @"mode": _mode}];
		return;
	}
	JCItem *item = [self actionAtIndexPath:indexPath];
	switch (item.parameter) {
		case JCParameterNone:
			if ([_assigned containsObject:item.identifier]) {
				[_assigned removeObject:item.identifier];
				[self save];
			} else {
				[self addAction:item.identifier];
			}
			break;
		case JCParameterApp: {
			// Ask about the free version's limit before the app list, not after an app is picked.
			__weak typeof(self) weakSelf = self;
			[self whenRoomForNewAction:^{
				JCPAppPickerController *picker = [[JCPAppPickerController alloc] initPickingAppWithHandler:^(NSString *bundleID) {
					[weakSelf addAction:[JCCatalog actionWithIdentifier:@"app" parameter:bundleID]];
				}];
				[weakSelf.navigationController pushViewController:picker animated:YES];
			}];
			break;
		}
		case JCParameterText: {
			__weak typeof(self) weakSelf = self;
			[self whenRoomForNewAction:^{
				[weakSelf askForTextFor:item];
			}];
			break;
		}
	}
}

- (BOOL)tableView:(UITableView *)tableView canEditRowAtIndexPath:(NSIndexPath *)indexPath {
	return indexPath.section == 0 && _assigned.count > 0;
}

- (NSString *)tableView:(UITableView *)tableView titleForDeleteConfirmationButtonForRowAtIndexPath:(NSIndexPath *)indexPath {
	return @"Remove";
}

- (void)tableView:(UITableView *)tableView commitEditingStyle:(UITableViewCellEditingStyle)editingStyle forRowAtIndexPath:(NSIndexPath *)indexPath {
	if (editingStyle != UITableViewCellEditingStyleDelete || indexPath.section != 0 || indexPath.row >= (NSInteger)_assigned.count) return;
	[_assigned removeObjectAtIndex:indexPath.row];
	[self save];
}

@end
