#import "JCPAppPickerController.h"
#import "JCPApps.h"
#import "JCShared.h"
#import "JCSettings.h"

@implementation JCPAppPickerController {
	JCPAppPicked _handler; // nil: choosing the apps Jax Configurator is turned off in
	UITableView *_tableView;
	UISearchBar *_searchBar;
	NSArray<JCPApp *> *_apps;
	NSArray<JCPApp *> *_shown;
	NSMutableSet<NSString *> *_disabled;
}

- (instancetype)initPickingAppWithHandler:(JCPAppPicked)handler {
	if ((self = [super init])) _handler = [handler copy];
	return self;
}

- (void)loadView {
	_tableView = [[UITableView alloc] initWithFrame:UIScreen.mainScreen.bounds style:UITableViewStyleInsetGrouped];
	_tableView.dataSource = self;
	_tableView.delegate = self;
	_tableView.keyboardDismissMode = UIScrollViewKeyboardDismissModeOnDrag;
	_searchBar = [[UISearchBar alloc] initWithFrame:CGRectMake(0, 0, 320, 56)];
	_searchBar.searchBarStyle = UISearchBarStyleMinimal;
	_searchBar.placeholder = @"Search";
	_searchBar.delegate = self;
	_searchBar.autocorrectionType = UITextAutocorrectionTypeNo;
	_tableView.tableHeaderView = _searchBar;
	self.view = _tableView;
}

- (void)viewDidLoad {
	[super viewDidLoad];
	self.title = _handler ? @"Open App" : @"Turned Off in Apps";
	if (!_handler) {
		NSArray *disabled = [JCSettings objectForKey:JCKeyDisabledApps];
		_disabled = [NSMutableSet setWithArray:[disabled isKindOfClass:NSArray.class] ? disabled : @[]];
	}
	__weak typeof(self) weakSelf = self;
	dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
		NSArray<JCPApp *> *apps = [JCPApps installedApps];
		dispatch_async(dispatch_get_main_queue(), ^{
			[weakSelf showApps:apps];
		});
	});
}

- (void)showApps:(NSArray<JCPApp *> *)apps {
	_apps = apps;
	[self filter];
}

- (void)filter {
	NSString *query = [_searchBar.text stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceCharacterSet];
	if (!query.length) {
		_shown = _apps;
	} else {
		NSPredicate *predicate = [NSPredicate predicateWithFormat:@"name CONTAINS[cd] %@ OR bundleID CONTAINS[cd] %@", query, query];
		_shown = [_apps filteredArrayUsingPredicate:predicate];
	}
	[_tableView reloadData];
}

- (void)searchBar:(UISearchBar *)searchBar textDidChange:(NSString *)searchText {
	[self filter];
}

- (void)searchBarSearchButtonClicked:(UISearchBar *)searchBar {
	[searchBar resignFirstResponder];
}

#pragma mark - Table

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
	return _apps ? _shown.count : 1;
}

- (NSString *)tableView:(UITableView *)tableView titleForFooterInSection:(NSInteger)section {
	if (_handler) return nil;
	return @"While one of these apps is open, Jax Configurator leaves every button and gesture alone.";
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
	UITableViewCell *cell = [tableView dequeueReusableCellWithIdentifier:@"App"] ?: [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:@"App"];
	UIListContentConfiguration *content = [UIListContentConfiguration subtitleCellConfiguration];
	if (!_apps) {
		content.text = @"Loading apps…";
		content.textProperties.color = UIColor.secondaryLabelColor;
		cell.contentConfiguration = content;
		cell.accessoryType = UITableViewCellAccessoryNone;
		cell.selectionStyle = UITableViewCellSelectionStyleNone;
		return cell;
	}
	JCPApp *app = _shown[indexPath.row];
	content.text = app.name;
	content.secondaryText = app.bundleID;
	content.secondaryTextProperties.color = UIColor.secondaryLabelColor;
	content.image = [JCPApps iconForBundleID:app.bundleID];
	cell.contentConfiguration = content;
	cell.selectionStyle = UITableViewCellSelectionStyleDefault;
	cell.accessoryType = !_handler && [_disabled containsObject:app.bundleID] ? UITableViewCellAccessoryCheckmark : UITableViewCellAccessoryNone;
	return cell;
}

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
	[tableView deselectRowAtIndexPath:indexPath animated:YES];
	if (!_apps || indexPath.row >= (NSInteger)_shown.count) return;
	JCPApp *app = _shown[indexPath.row];
	if (_handler) {
		_handler(app.bundleID);
		[self.navigationController popViewControllerAnimated:YES];
		return;
	}
	if ([_disabled containsObject:app.bundleID]) {
		[_disabled removeObject:app.bundleID];
	} else {
		[_disabled addObject:app.bundleID];
	}
	[JCSettings setObject:[_disabled.allObjects sortedArrayUsingSelector:@selector(compare:)] forKey:JCKeyDisabledApps];
	[JCSettings postChanged];
	[tableView reloadRowsAtIndexPaths:@[indexPath] withRowAnimation:UITableViewRowAnimationNone];
}

@end
