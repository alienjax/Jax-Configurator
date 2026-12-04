#import "JCPRegistrationController.h"
#import "JCPApps.h"
#import "JCShared.h"
#import "JCCatalog.h"
#import "JCSettings.h"
#import "JCLicense.h"

// ===== Texts (the same wording as Jax Cadence's registration window) =====
static NSString *const JCPTitle = @"Registration";
static NSString *const JCPIntroText = @"Enter the email address and registration code you received to unlock the full version. Leave blank for the free version.";
static NSString *const JCPEmailPlaceholder = @"Email Address";
static NSString *const JCPCodePlaceholder = @"Registration Code";
static NSString *const JCPSaveAndActivate = @"Save and Activate";
static NSString *const JCPBuyNow = @"Buy Now on OpenTipJar";
static NSString *const JCPFreeText = @"You can assign one action.";
static NSString *const JCPRegisteredText = @"Registered to %@.\nYou can assign as many actions as you like.";
static NSString *const JCPEnterEmailText = @"Enter the email address the registration code was issued for.";
static NSString *const JCPInvalidCodeText = @"Invalid registration code for this email address.";
static NSString *const JCPSuccessText = @"Registration successful!\nYou can now assign as many actions as you like.";

typedef NS_ENUM(NSInteger, JCPSection) {
	JCPSectionFields,
	JCPSectionSave,
	JCPSectionBuy, // only while unregistered
};

@implementation JCPRegistrationController {
	UITableView *_tableView;
	UITextField *_emailField;
	UITextField *_codeField;
	UITableViewCell *_emailCell;
	UITableViewCell *_codeCell;
	NSString *_status; // under Save and Activate: free, registered, or how the last try went
	BOOL _registered;
}

#pragma mark - Shared with the other pages

+ (NSString *)descriptionOfFreeAction {
	NSDictionary *running = [JCLicense assignmentsThatRun:[JCSettings assignments] registered:NO];
	for (NSString *event in running) {
		JCItem *item = [JCCatalog eventWithIdentifier:event];
		NSString *name = item ? [NSString stringWithFormat:@"%@: %@", item.group, item.title] : event;
		NSDictionary *byMode = running[event];
		for (NSString *mode in [JCCatalog modes]) {
			NSArray *actions = byMode[mode];
			if (![actions isKindOfClass:NSArray.class] || !actions.count) continue;
			return [NSString stringWithFormat:@"%@ (%@) → %@", name, [JCCatalog titleForMode:mode], [JCPApps titleOfAction:actions.firstObject]];
		}
	}
	return nil;
}

+ (void)openPurchasePage {
	[UIApplication.sharedApplication openURL:[NSURL URLWithString:JCPurchaseURL] options:@{} completionHandler:nil];
}

+ (void)offerFullVersionFrom:(UIViewController *)controller useInstead:(void (^)(void))useInstead {
	NSString *current = [self descriptionOfFreeAction];
	NSString *message = current
		? [NSString stringWithFormat:@"The free version runs one action, and this one is assigned already:\n\n%@\n\nA registration code unlocks as many as you like.", current]
		: @"The free version runs one action. A registration code unlocks as many as you like.";
	UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"Unlock Full Version" message:message preferredStyle:UIAlertControllerStyleAlert];
	if (useInstead) {
		[alert addAction:[UIAlertAction actionWithTitle:@"Use This One Instead" style:UIAlertActionStyleDefault handler:^(UIAlertAction *action) {
			useInstead();
		}]];
	}
	__weak UIViewController *weakController = controller;
	[alert addAction:[UIAlertAction actionWithTitle:@"Enter Registration Code" style:UIAlertActionStyleDefault handler:^(UIAlertAction *action) {
		[weakController.navigationController pushViewController:[JCPRegistrationController new] animated:YES];
	}]];
	[alert addAction:[UIAlertAction actionWithTitle:JCPBuyNow style:UIAlertActionStyleDefault handler:^(UIAlertAction *action) {
		[JCPRegistrationController openPurchasePage];
	}]];
	[alert addAction:[UIAlertAction actionWithTitle:@"Cancel" style:UIAlertActionStyleCancel handler:nil]];
	[controller presentViewController:alert animated:YES completion:nil];
}

// Upper case and no spaces, at most 20 characters. From pasted text like "Registration code: JAX-…", only the code.
+ (NSString *)cleanedCode:(NSString *)text {
	NSString *code = [[(text ?: @"").uppercaseString componentsSeparatedByCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet] componentsJoinedByString:@""];
	NSRange prefix = [code rangeOfString:@"JAX-"];
	if (prefix.location != NSNotFound && prefix.location > 0) code = [code substringFromIndex:prefix.location];
	if (code.length > JCLicenseKeyLength) code = [code substringToIndex:JCLicenseKeyLength];
	return code;
}

#pragma mark - The page

- (void)loadView {
	_tableView = [[UITableView alloc] initWithFrame:UIScreen.mainScreen.bounds style:UITableViewStyleInsetGrouped];
	_tableView.dataSource = self;
	_tableView.delegate = self;
	_tableView.keyboardDismissMode = UIScrollViewKeyboardDismissModeOnDrag;
	self.view = _tableView;
}

- (void)viewDidLoad {
	[super viewDidLoad];
	self.title = JCPTitle;

	UIFont *body = [UIFont preferredFontForTextStyle:UIFontTextStyleBody];
	_emailField = [UITextField new];
	_emailField.placeholder = JCPEmailPlaceholder;
	_emailField.font = body;
	_emailField.keyboardType = UIKeyboardTypeEmailAddress;
	_emailField.textContentType = UITextContentTypeEmailAddress;
	_emailField.autocapitalizationType = UITextAutocapitalizationTypeNone;
	_emailField.autocorrectionType = UITextAutocorrectionTypeNo;
	_emailField.spellCheckingType = UITextSpellCheckingTypeNo;
	_emailField.returnKeyType = UIReturnKeyNext;
	_emailField.clearButtonMode = UITextFieldViewModeWhileEditing;
	_emailField.delegate = self;
	_emailCell = [self cellWithField:_emailField];

	_codeField = [UITextField new];
	_codeField.placeholder = JCPCodePlaceholder;
	_codeField.font = [UIFont monospacedSystemFontOfSize:body.pointSize weight:UIFontWeightRegular];
	_codeField.keyboardType = UIKeyboardTypeASCIICapable;
	_codeField.autocapitalizationType = UITextAutocapitalizationTypeAllCharacters;
	_codeField.autocorrectionType = UITextAutocorrectionTypeNo;
	_codeField.spellCheckingType = UITextSpellCheckingTypeNo;
	_codeField.smartDashesType = UITextSmartDashesTypeNo;
	_codeField.smartQuotesType = UITextSmartQuotesTypeNo;
	_codeField.smartInsertDeleteType = UITextSmartInsertDeleteTypeNo;
	_codeField.returnKeyType = UIReturnKeyDone;
	_codeField.clearButtonMode = UITextFieldViewModeWhileEditing;
	_codeField.delegate = self;
	_codeCell = [self cellWithField:_codeField];

	[JCSettings synchronize];
	NSString *email = [JCLicense registeredEmail];
	_registered = email != nil;
	if (_registered) {
		_emailField.text = email;
		NSString *code = [JCSettings objectForKey:JCKeyLicenseKey];
		_codeField.text = [code isKindOfClass:NSString.class] ? code : nil;
		_status = [NSString stringWithFormat:JCPRegisteredText, email];
	} else {
		_status = JCPFreeText;
	}
}

- (UITableViewCell *)cellWithField:(UITextField *)field {
	UITableViewCell *cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:nil];
	cell.selectionStyle = UITableViewCellSelectionStyleNone;
	field.translatesAutoresizingMaskIntoConstraints = NO;
	[cell.contentView addSubview:field];
	UILayoutGuide *margins = cell.contentView.layoutMarginsGuide;
	[NSLayoutConstraint activateConstraints:@[
		[field.leadingAnchor constraintEqualToAnchor:margins.leadingAnchor],
		[field.trailingAnchor constraintEqualToAnchor:margins.trailingAnchor],
		[field.topAnchor constraintEqualToAnchor:cell.contentView.topAnchor],
		[field.bottomAnchor constraintEqualToAnchor:cell.contentView.bottomAnchor],
		[field.heightAnchor constraintGreaterThanOrEqualToConstant:44],
	]];
	return cell;
}

- (void)saveAndActivate {
	[self.view endEditing:YES];
	NSString *email = [(_emailField.text ?: @"") stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
	NSString *code = [JCPRegistrationController cleanedCode:_codeField.text];
	UINotificationFeedbackGenerator *feedback = [UINotificationFeedbackGenerator new];

	if (!email.length && !code.length) {
		// Both left blank: the free version.
		if (_registered) [JCLicense removeRegistration];
		_registered = NO;
		_status = JCPFreeText;
	} else if (![JCLicense isPlausibleEmail:email]) {
		_status = JCPEnterEmailText;
		[feedback notificationOccurred:UINotificationFeedbackTypeError];
	} else if (![JCLicense registerEmail:email key:code]) {
		_status = JCPInvalidCodeText;
		[feedback notificationOccurred:UINotificationFeedbackTypeError];
	} else {
		_registered = YES;
		_emailField.text = [JCLicense normalizedEmail:email];
		_codeField.text = [JCLicense normalizedKey:code];
		_status = JCPSuccessText;
		[feedback notificationOccurred:UINotificationFeedbackTypeSuccess];
	}
	[_tableView reloadData];
}

#pragma mark - Text fields

- (BOOL)textFieldShouldReturn:(UITextField *)textField {
	if (textField == _emailField) {
		[_codeField becomeFirstResponder];
	} else {
		[self saveAndActivate];
	}
	return NO;
}

- (BOOL)textField:(UITextField *)textField shouldChangeCharactersInRange:(NSRange)range replacementString:(NSString *)string {
	if (textField == _emailField) {
		// The generator's "Copy Email and Code" text pasted in whole: fill in both fields.
		if ([string rangeOfString:@"JAX-" options:NSCaseInsensitiveSearch].location == NSNotFound) return YES;
		NSString *email = nil, *code = nil;
		for (NSString *word in [string componentsSeparatedByCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet]) {
			if (!email && [JCLicense isPlausibleEmail:word]) email = word;
			if (!code && [word.uppercaseString hasPrefix:@"JAX-"]) code = word;
		}
		if (!email || !code) return YES;
		_emailField.text = email;
		_codeField.text = [JCPRegistrationController cleanedCode:code];
		return NO;
	}
	NSString *proposed = [(textField.text ?: @"") stringByReplacingCharactersInRange:range withString:string];
	NSString *cleaned = [JCPRegistrationController cleanedCode:proposed];
	if ([cleaned isEqualToString:proposed]) return YES;
	textField.text = cleaned;
	return NO;
}

#pragma mark - Table

- (NSInteger)numberOfSectionsInTableView:(UITableView *)tableView {
	return _registered ? JCPSectionBuy : JCPSectionBuy + 1;
}

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
	return section == JCPSectionFields ? 2 : 1;
}

- (NSString *)tableView:(UITableView *)tableView titleForFooterInSection:(NSInteger)section {
	if (section == JCPSectionFields) return JCPIntroText;
	if (section == JCPSectionSave) return _status;
	return nil;
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
	if (indexPath.section == JCPSectionFields) return indexPath.row == 0 ? _emailCell : _codeCell;
	UITableViewCell *cell = [tableView dequeueReusableCellWithIdentifier:@"Button"] ?: [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:@"Button"];
	UIListContentConfiguration *content = [UIListContentConfiguration cellConfiguration];
	content.text = indexPath.section == JCPSectionSave ? JCPSaveAndActivate : JCPBuyNow;
	content.textProperties.color = self.view.tintColor;
	cell.contentConfiguration = content;
	return cell;
}

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
	[tableView deselectRowAtIndexPath:indexPath animated:YES];
	if (indexPath.section == JCPSectionFields) {
		[(indexPath.row == 0 ? _emailField : _codeField) becomeFirstResponder];
	} else if (indexPath.section == JCPSectionSave) {
		[self saveAndActivate];
	} else {
		[JCPRegistrationController openPurchasePage];
	}
}

@end
