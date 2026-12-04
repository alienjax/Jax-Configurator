#import "JCPEventsController.h"
#import "JCPActionsController.h"
#import "JCPApps.h"
#import "JCShared.h"
#import "JCCatalog.h"
#import "JCSettings.h"
#import <Preferences/PSSpecifier.h>

@implementation JCPEventsController {
	NSString *_mode;
	UITableView *_tableView;
	NSArray<NSString *> *_groups;
	NSDictionary<NSString *, NSArray<JCItem *> *> *_eventsByGroup;
}

- (instancetype)initWithMode:(NSString *)mode {
	if ((self = [super init])) _mode = [mode copy];
	return self;
}

- (NSString *)mode {
	if (!_mode) {
		// Opened from the first page: the mode came with the row's specifier.
		NSString *mode = [self.specifier propertyForKey:@"jrMode"];
		_mode = [mode isKindOfClass:NSString.class] ? mode : JCModeAnywhere;
	}
	return _mode;
}

- (void)loadView {
	_tableView = [[UITableView alloc] initWithFrame:UIScreen.mainScreen.bounds style:UITableViewStyleInsetGrouped];
	_tableView.dataSource = self;
	_tableView.delegate = self;
	self.view = _tableView;
}

- (void)viewDidLoad {
	[super viewDidLoad];
	self.title = [JCCatalog titleForMode:self.mode];
	[JCCatalog reloadExtensions];
	JCModeMask mask = [JCCatalog maskForMode:self.mode];
	NSMutableArray *events = [NSMutableArray array];
	for (JCItem *item in [JCCatalog events]) {
		if (item.modes & mask) [events addObject:item];
	}
	_groups = [JCCatalog groupsOfItems:events];
	NSMutableDictionary *byGroup = [NSMutableDictionary dictionary];
	for (NSString *group in _groups) byGroup[group] = [JCCatalog items:events inGroup:group];
	_eventsByGroup = byGroup;
}

- (void)viewWillAppear:(BOOL)animated {
	[super viewWillAppear:animated];
	[JCSettings synchronize];
	[_tableView reloadData];
}

- (JCItem *)eventAtIndexPath:(NSIndexPath *)indexPath {
	return _eventsByGroup[_groups[indexPath.section]][indexPath.row];
}

- (NSString *)titlesOfActions:(NSArray<NSString *> *)actions {
	NSMutableArray *titles = [NSMutableArray array];
	for (NSString *action in actions) [titles addObject:[JCPApps titleOfAction:action]];
	return [titles componentsJoinedByString:@", "];
}

#pragma mark - Table

- (NSInteger)numberOfSectionsInTableView:(UITableView *)tableView {
	return _groups.count;
}

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
	return _eventsByGroup[_groups[section]].count;
}

- (NSString *)tableView:(UITableView *)tableView titleForHeaderInSection:(NSInteger)section {
	return _groups[section];
}

- (NSString *)tableView:(UITableView *)tableView titleForFooterInSection:(NSInteger)section {
	return [JCCatalog noteForGroup:_groups[section]];
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
	UITableViewCell *cell = [tableView dequeueReusableCellWithIdentifier:@"Event"] ?: [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:@"Event"];
	JCItem *event = [self eventAtIndexPath:indexPath];
	UIListContentConfiguration *content = [UIListContentConfiguration subtitleCellConfiguration];
	content.text = event.title;
	content.secondaryTextProperties.color = UIColor.secondaryLabelColor;

	NSArray *actions = [JCSettings actionsForEvent:event.identifier mode:self.mode];
	if (actions.count) {
		content.secondaryText = [self titlesOfActions:actions];
		content.secondaryTextProperties.color = UIColor.systemBlueColor;
	} else if (![self.mode isEqualToString:JCModeAnywhere]) {
		NSArray *anywhere = [JCSettings actionsForEvent:event.identifier mode:JCModeAnywhere];
		if (anywhere.count) content.secondaryText = [@"Anywhere: " stringByAppendingString:[self titlesOfActions:anywhere]];
	}
	cell.contentConfiguration = content;
	cell.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
	return cell;
}

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
	[tableView deselectRowAtIndexPath:indexPath animated:YES];
	JCPActionsController *actions = [[JCPActionsController alloc] initWithEvent:[self eventAtIndexPath:indexPath] mode:self.mode];
	[self.navigationController pushViewController:actions animated:YES];
}

@end
