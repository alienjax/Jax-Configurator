#import "JCPAssignmentsController.h"
#import "JCPActionsController.h"
#import "JCPApps.h"
#import "JCShared.h"
#import "JCCatalog.h"
#import "JCSettings.h"
#import "JCLicense.h"

static NSArray *JCPActionsIn(NSDictionary *assignments, NSString *event, NSString *mode) {
	NSDictionary *byMode = assignments[event];
	NSArray *actions = [byMode isKindOfClass:NSDictionary.class] ? byMode[mode] : nil;
	return [actions isKindOfClass:NSArray.class] ? actions : @[];
}

@implementation JCPAssignmentsController {
	UITableView *_tableView;
	NSDictionary *_assignments;
	NSDictionary *_running; // what runs: everything once registered, otherwise the free version's one action
	BOOL _registered;
	NSArray<NSString *> *_modes; // the places that have something assigned, in Settings' order
	NSDictionary<NSString *, NSArray<JCItem *> *> *_events; // each place's assigned events
}

- (void)loadView {
	_tableView = [[UITableView alloc] initWithFrame:UIScreen.mainScreen.bounds style:UITableViewStyleInsetGrouped];
	_tableView.dataSource = self;
	_tableView.delegate = self;
	self.view = _tableView;
}

- (void)viewDidLoad {
	[super viewDidLoad];
	self.title = @"All Assignments";
	[JCCatalog reloadExtensions];
}

- (void)viewWillAppear:(BOOL)animated {
	[super viewWillAppear:animated];
	[self reload];
}

// The assigned events in the order the free version picks the one that runs: Settings' order, then anything Settings
// doesn't list (another tweak's events, say) alphabetically.
- (NSArray<JCItem *> *)assignedEvents {
	NSMutableArray<JCItem *> *events = [NSMutableArray array];
	NSMutableSet<NSString *> *listed = [NSMutableSet set];
	for (JCItem *item in [JCCatalog events]) {
		if ([item.identifier hasPrefix:@"ext:"] || !_assignments[item.identifier]) continue;
		[events addObject:item];
		[listed addObject:item.identifier];
	}
	NSMutableArray<NSString *> *others = [NSMutableArray array];
	for (id identifier in _assignments) {
		if ([identifier isKindOfClass:NSString.class] && ![listed containsObject:identifier]) [others addObject:identifier];
	}
	for (NSString *identifier in [others sortedArrayUsingSelector:@selector(compare:)]) {
		JCItem *item = [JCCatalog eventWithIdentifier:identifier];
		if (!item) {
			// An event nothing provides any more, such as one from a tweak that's been removed.
			item = [JCItem new];
			item.identifier = identifier;
			item.title = identifier;
			item.group = @"";
			item.modes = JCModeMaskAll;
		}
		[events addObject:item];
	}
	return events;
}

- (void)reload {
	[JCSettings synchronize];
	_assignments = [JCSettings assignments];
	_registered = [JCLicense isRegistered];
	_running = [JCLicense assignmentsThatRun:_assignments registered:_registered];
	NSArray<JCItem *> *events = [self assignedEvents];
	NSMutableArray *modes = [NSMutableArray array];
	NSMutableDictionary *byMode = [NSMutableDictionary dictionary];
	for (NSString *mode in [JCCatalog modes]) {
		NSMutableArray *here = [NSMutableArray array];
		for (JCItem *event in events) {
			if (JCPActionsIn(_assignments, event.identifier, mode).count) [here addObject:event];
		}
		if (!here.count) continue;
		[modes addObject:mode];
		byMode[mode] = here;
	}
	_modes = modes;
	_events = byMode;
	[_tableView reloadData];
}

- (JCItem *)eventAtIndexPath:(NSIndexPath *)indexPath {
	return _events[_modes[indexPath.section]][indexPath.row];
}

// "Home Button: Double Press"; titles that say it all on their own ("Volume Up: Press", "Charger Connected") stay as
// they are.
- (NSString *)nameOfEvent:(JCItem *)event {
	if (event.quiet || !event.group.length || [event.title containsString:@":"]) return event.title;
	return [NSString stringWithFormat:@"%@: %@", event.group, event.title];
}

#pragma mark - Table

- (NSInteger)numberOfSectionsInTableView:(UITableView *)tableView {
	return MAX(_modes.count, 1);
}

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
	return _modes.count ? _events[_modes[section]].count : 0;
}

- (NSString *)tableView:(UITableView *)tableView titleForHeaderInSection:(NSInteger)section {
	return _modes.count ? [JCCatalog titleForMode:_modes[section]] : nil;
}

- (NSString *)tableView:(UITableView *)tableView titleForFooterInSection:(NSInteger)section {
	if (!_modes.count) return @"Nothing is assigned yet. Pick a place under Assign Actions to start.";
	if (section == (NSInteger)_modes.count - 1) return @"Tap one to change it, or swipe left to remove it.";
	return nil;
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
	UITableViewCell *cell = [tableView dequeueReusableCellWithIdentifier:@"Assignment"] ?: [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:@"Assignment"];
	JCItem *event = [self eventAtIndexPath:indexPath];
	NSString *mode = _modes[indexPath.section];
	NSArray *actions = JCPActionsIn(_assignments, event.identifier, mode);
	NSMutableArray *titles = [NSMutableArray array];
	for (NSString *action in actions) [titles addObject:[JCPApps titleOfAction:action]];

	UIListContentConfiguration *content = [UIListContentConfiguration subtitleCellConfiguration];
	content.text = [self nameOfEvent:event];
	NSString *detail = [titles componentsJoinedByString:@", "];
	content.secondaryTextProperties.color = UIColor.systemBlueColor;
	NSUInteger runs = JCPActionsIn(_running, event.identifier, mode).count;
	if (!_registered && runs < actions.count) {
		detail = [detail stringByAppendingString:runs ? @"\nOnly the first runs in the free version." : @"\nNot running: the free version runs one action."];
		content.secondaryTextProperties.color = UIColor.secondaryLabelColor;
	}
	content.secondaryText = detail;
	cell.contentConfiguration = content;
	cell.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
	return cell;
}

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
	[tableView deselectRowAtIndexPath:indexPath animated:YES];
	JCPActionsController *actions = [[JCPActionsController alloc] initWithEvent:[self eventAtIndexPath:indexPath] mode:_modes[indexPath.section]];
	[self.navigationController pushViewController:actions animated:YES];
}

- (UISwipeActionsConfiguration *)tableView:(UITableView *)tableView trailingSwipeActionsConfigurationForRowAtIndexPath:(NSIndexPath *)indexPath {
	JCItem *event = [self eventAtIndexPath:indexPath];
	NSString *mode = _modes[indexPath.section];
	__weak typeof(self) weakSelf = self;
	UIContextualAction *remove = [UIContextualAction contextualActionWithStyle:UIContextualActionStyleDestructive title:@"Remove" handler:^(UIContextualAction *action, UIView *sourceView, void (^completion)(BOOL)) {
		[JCSettings setActions:nil forEvent:event.identifier mode:mode];
		[JCSettings postChanged];
		completion(YES);
		[weakSelf reload];
	}];
	return [UISwipeActionsConfiguration configurationWithActions:@[remove]];
}

@end
