#import "JCPReportController.h"
#import "JCShared.h"
#import "JCCatalog.h"
#import "JCSettings.h"
#import <notify.h>

typedef NS_ENUM(NSInteger, JCPReportState) {
	JCPReportStateWaiting,
	JCPReportStateNoAnswer,
	JCPReportStateReady,
};

@implementation JCPReportController {
	UITableView *_tableView;
	JCPReportState _state;
	int _token;
	NSDictionary *_report;
	NSArray<NSArray *> *_sections; // [title, [JCItem], availability]
}

- (void)loadView {
	_tableView = [[UITableView alloc] initWithFrame:UIScreen.mainScreen.bounds style:UITableViewStyleInsetGrouped];
	_tableView.dataSource = self;
	_tableView.delegate = self;
	_tableView.allowsSelection = NO;
	self.view = _tableView;
}

- (void)viewDidLoad {
	[super viewDidLoad];
	self.title = @"Compatibility Check";
	__weak typeof(self) weakSelf = self;
	notify_register_dispatch(JCNotifyReportReady, &_token, dispatch_get_main_queue(), ^(int token) {
		[weakSelf reportArrived];
	});
	[JCSettings setObject:nil forKey:JCKeyReport];
	[JCSettings sendCommand:@{@"type": @"report"}];
	dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(3 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
		[weakSelf noAnswer];
	});
}

- (void)dealloc {
	if (_token) notify_cancel(_token);
}

- (void)noAnswer {
	if (_state != JCPReportStateWaiting) return;
	_state = JCPReportStateNoAnswer;
	[_tableView reloadData];
}

- (void)reportArrived {
	[JCSettings synchronize];
	NSDictionary *report = [JCSettings objectForKey:JCKeyReport];
	if (![report isKindOfClass:NSDictionary.class]) return;
	_report = report;
	_state = JCPReportStateReady;
	NSDictionary *events = [report[@"events"] isKindOfClass:NSDictionary.class] ? report[@"events"] : @{};
	NSDictionary *actions = [report[@"actions"] isKindOfClass:NSDictionary.class] ? report[@"actions"] : @{};
	_sections = @[
		@[@"Events", [JCCatalog events], events],
		@[@"Actions", [JCCatalog actions], actions],
	];
	[_tableView reloadData];
}

- (NSUInteger)countWorking:(NSArray<JCItem *> *)items in:(NSDictionary *)availability {
	NSUInteger count = 0;
	for (JCItem *item in items) {
		if ([availability[item.identifier] boolValue]) count++;
	}
	return count;
}

#pragma mark - Table

- (NSInteger)numberOfSectionsInTableView:(UITableView *)tableView {
	return _state == JCPReportStateReady ? 1 + _sections.count : 1;
}

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
	if (_state != JCPReportStateReady) return 1;
	if (section == 0) return 2;
	return [_sections[section - 1][1] count];
}

- (NSString *)tableView:(UITableView *)tableView titleForHeaderInSection:(NSInteger)section {
	if (_state != JCPReportStateReady || section == 0) return nil;
	return _sections[section - 1][0];
}

- (NSString *)tableView:(UITableView *)tableView titleForFooterInSection:(NSInteger)section {
	if (_state == JCPReportStateNoAnswer) return @"SpringBoard didn't answer. Jax Configurator might not be loaded (Safe Mode, or no respring since installing it), or it's turned off in your tweak manager.";
	if (_state == JCPReportStateReady && section == 0) return @"Unavailable means a private method the event or action needs isn't there on this iOS version, so it does nothing instead of crashing SpringBoard. Some can still fail when run; Diagnostics shows what happens.";
	return nil;
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
	UITableViewCell *cell = [tableView dequeueReusableCellWithIdentifier:@"Row"] ?: [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleValue1 reuseIdentifier:@"Row"];
	UIListContentConfiguration *content = [UIListContentConfiguration valueCellConfiguration];
	cell.accessoryType = UITableViewCellAccessoryNone;
	if (_state == JCPReportStateWaiting) {
		content.text = @"Asking SpringBoard…";
	} else if (_state == JCPReportStateNoAnswer) {
		content.text = @"No answer";
	} else if (indexPath.section == 0) {
		if (indexPath.row == 0) {
			content.text = @"iOS";
			content.secondaryText = [_report[@"system"] description];
		} else {
			NSUInteger working = 0, total = 0;
			for (NSArray *section in _sections) {
				working += [self countWorking:section[1] in:section[2]];
				total += [section[1] count];
			}
			content.text = @"Available";
			content.secondaryText = [NSString stringWithFormat:@"%lu of %lu", (unsigned long)working, (unsigned long)total];
		}
	} else {
		NSArray *section = _sections[indexPath.section - 1];
		JCItem *item = section[1][indexPath.row];
		BOOL works = [section[2][item.identifier] boolValue];
		content.text = [item.group isEqualToString:item.title] ? item.title : [NSString stringWithFormat:@"%@: %@", item.group, item.title];
		content.secondaryText = works ? nil : @"Unavailable";
		content.secondaryTextProperties.color = UIColor.systemRedColor;
		cell.accessoryType = works ? UITableViewCellAccessoryCheckmark : UITableViewCellAccessoryNone;
	}
	cell.contentConfiguration = content;
	return cell;
}

@end
