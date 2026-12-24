// ignore: unused_import
import 'package:intl/intl.dart' as intl;

import 'app_localizations.dart';

// ignore_for_file: type=lint

/// The translations for English (`en`).
class AppLocalizationsEn extends AppLocalizations {
  AppLocalizationsEn([String locale = 'en']) : super(locale);

  @override
  String get cancel => 'Cancel';

  @override
  String get retry => 'Retry';

  @override
  String get tabPlan => 'Plan';

  @override
  String get delete => 'Delete';

  @override
  String get undo => 'Undo';

  @override
  String get add => 'Add';

  @override
  String get nameHint => 'Name';

  @override
  String get productNameHint => 'Name';

  @override
  String get save => 'Save';

  @override
  String get continueLabel => 'Continue';

  @override
  String get create => 'Create';

  @override
  String get join => 'Join';

  @override
  String get rename => 'Rename';

  @override
  String get rowRename => 'Rename';

  @override
  String get remove => 'Remove';

  @override
  String get system => 'System';

  @override
  String get offline => 'Offline';

  @override
  String get failedToLoad => 'Failed to load';

  @override
  String get personalList => 'Personal';

  @override
  String get member => 'Member';

  @override
  String get owner => 'Owner';

  @override
  String get you => 'You';

  @override
  String get inviteCode => 'Invite code';

  @override
  String get copyCode => 'Copy code';

  @override
  String get leaveGroup => 'Leave group';

  @override
  String get deleteGroup => 'Delete group';

  @override
  String get codeCopied => 'Code copied';

  @override
  String removeMemberTitle(String name) {
    return 'Remove $name?';
  }

  @override
  String removeMemberBody(String name, String group) {
    return '$name stops seeing $group.';
  }

  @override
  String get keepMember => 'Keep';

  @override
  String leaveGroupTitle(String group) {
    return 'Leave $group?';
  }

  @override
  String get leaveGroupBody => 'You stop seeing its lists.';

  @override
  String get stay => 'Stay';

  @override
  String deleteGroupTitle(String group) {
    return 'Delete $group?';
  }

  @override
  String get deleteGroupBody => 'Its lists and plans are deleted for everyone.';

  @override
  String get keepGroup => 'Keep group';

  @override
  String get history => 'History';

  @override
  String get noPurchasesYet => 'No purchases yet';

  @override
  String get historyTotal => 'Total';

  @override
  String historySaved(String amount) {
    return 'Saved $amount';
  }

  @override
  String get today => 'Today';

  @override
  String get yesterday => 'Yesterday';

  @override
  String addedCount(int n) {
    return 'Added: $n';
  }

  @override
  String markedCount(int n) {
    return 'Marked: $n';
  }

  @override
  String doneCount(int n) {
    return 'Done $n';
  }

  @override
  String get couldntSave => 'Couldn\'t save, try again';

  @override
  String get done => 'Done';

  @override
  String get notify => 'Notify';

  @override
  String get select => 'Select';

  @override
  String get menu => 'Menu';

  @override
  String get menuUpdateAvailable => 'Menu, update available';

  @override
  String get sort => 'Sort';

  @override
  String get templates => 'Templates';

  @override
  String get settings => 'Settings';

  @override
  String get signInWithGoogle => 'Sign in with Google';

  @override
  String get continueWithoutAccount => 'Continue without account';

  @override
  String enterNameLength(int max) {
    return 'Enter 1-$max characters';
  }

  @override
  String get theme => 'Theme';

  @override
  String get light => 'Light';

  @override
  String get dark => 'Dark';

  @override
  String get textSize => 'Text size';

  @override
  String get language => 'Language';

  @override
  String secondsShort(int n) {
    return '$n s';
  }

  @override
  String minutesShort(int n) {
    return '$n min';
  }

  @override
  String get signOut => 'Sign out';

  @override
  String get deleteAccount => 'Delete account';

  @override
  String get failedSignOut => 'Failed to sign out';

  @override
  String get deleteAccountTitle => 'Delete account?';

  @override
  String get deleteAccountBody =>
      'You leave all groups and your data is deleted. This cannot be undone.';

  @override
  String get keepAccount => 'Keep account';

  @override
  String get couldntConfirm => 'Couldn\'t confirm. Try again.';

  @override
  String get failedDeleteAccount => 'Failed to delete the account';

  @override
  String get enterName => 'Enter a name';

  @override
  String get noGroupWithCode => 'No group with this code';

  @override
  String get groupFull => 'This group is full';

  @override
  String get noConnection => 'No connection';

  @override
  String get somethingWrong => 'Something went wrong';

  @override
  String get newGroup => 'New group';

  @override
  String get groupNameHint => 'Group name';

  @override
  String get joinGroup => 'Join group';

  @override
  String get codeHint => 'Code';

  @override
  String get renameGroup => 'Rename group';

  @override
  String get groupSettings => 'Group settings';

  @override
  String get deleted => 'Deleted';

  @override
  String get couldntSignIn => 'Couldn\'t sign in';

  @override
  String get signInToUseGroups => 'Sign in to use groups';

  @override
  String get notNow => 'Not now';

  @override
  String get signIn => 'Sign in';

  @override
  String get sortAlphabetical => 'Alphabetical';

  @override
  String get sortFrequent => 'Most frequent';

  @override
  String get sortRecent => 'Recently bought';

  @override
  String get licenses => 'Licenses';

  @override
  String get version => 'Version';

  @override
  String updateTo(String version) {
    return 'Update to $version';
  }

  @override
  String get ai => 'AI';

  @override
  String get nameTaken => 'Already in the list';

  @override
  String get archive => 'Archive';

  @override
  String get restore => 'Restore';

  @override
  String get photoTooltip => 'Photo';

  @override
  String get couldntSavePhoto => 'Couldn\'t save the photo';

  @override
  String get cameraDenied => 'No access to the camera';

  @override
  String get cameraUnavailable => 'The camera is not available';

  @override
  String get cameraLamp => 'Lamp';

  @override
  String get cameraShoot => 'Take photo';

  @override
  String get cameraGallery => 'Gallery';

  @override
  String get closeCamera => 'Close';

  @override
  String get allowAccess => 'Allow access';

  @override
  String get openGallery => 'Open gallery';

  @override
  String get tryAgain => 'Try again';

  @override
  String get changeKey => 'Change key';

  @override
  String get couldntOpenPhoto => 'Couldn\'t open the photo';

  @override
  String get retakePhoto => 'Retake';

  @override
  String receiptIsThisYour(String name) {
    return 'Is this your $name?';
  }

  @override
  String get receiptYes => 'Yes';

  @override
  String apiKeyRejected(String provider) {
    return '$provider did not accept the API key';
  }

  @override
  String get accountId => 'Account ID';

  @override
  String get invalidAccountId => 'That is not an Account ID';

  @override
  String get reset => 'Reset';

  @override
  String get apiKey => 'API key';

  @override
  String get invalidApiKey => 'That is not an API key';

  @override
  String get download => 'Download';

  @override
  String get install => 'Install';

  @override
  String get amount => 'Amount';

  @override
  String get amountMore => 'More';

  @override
  String get amountLess => 'Less';

  @override
  String amountCount(int count) {
    return 'x$count';
  }

  @override
  String get unitKg => 'kg';

  @override
  String get unitG => 'g';

  @override
  String get unitL => 'L';

  @override
  String get unitMl => 'ml';

  @override
  String get allProducts => 'All products';

  @override
  String get newProduct => 'New product';

  @override
  String get alreadyInPlan => 'Already in Plan';

  @override
  String get planEmpty => 'Nothing to buy';

  @override
  String get allProductsEmpty => 'No products yet';

  @override
  String get moveToPlan => 'Move to Plan';

  @override
  String get moveToAllProducts => 'Move to All products';

  @override
  String groupAsksToBuy(int n, String names) {
    String _temp0 = intl.Intl.pluralLogic(
      n,
      locale: localeName,
      other: '$names ask to buy',
      one: '$names asks to buy',
    );
    return '$_temp0';
  }

  @override
  String groupAsksOnSale(int n, String names) {
    String _temp0 = intl.Intl.pluralLogic(
      n,
      locale: localeName,
      other: '$names ask to buy if on sale',
      one: '$names asks to buy if on sale',
    );
    return '$_temp0';
  }

  @override
  String groupOwnText(String name, String text) {
    return '$name: $text';
  }

  @override
  String groupWillBuy(String name) {
    return '$name will buy';
  }

  @override
  String get groupYouWillBuy => 'You will buy';

  @override
  String groupDidNotBuy(String name) {
    return '$name didn\'t buy';
  }

  @override
  String get groupStillToBuy => 'Still to buy';

  @override
  String stripMarked(String name) {
    return '$name marked';
  }

  @override
  String get stripYouMarked => 'You marked';

  @override
  String stripBought(String name) {
    return '$name bought';
  }

  @override
  String get hide => 'Hide';

  @override
  String markedIt(String name) {
    return '$name marked it';
  }

  @override
  String get markToo => 'Mark too';

  @override
  String get markAll => 'Mark all';

  @override
  String get unmarkAll => 'Unmark all';

  @override
  String get tellTheGroup => 'Tell the group';

  @override
  String tellProducts(int n, String names) {
    String _temp0 = intl.Intl.pluralLogic(
      n,
      locale: localeName,
      other: '$n products',
      one: '$n product',
    );
    return '$_temp0: $names';
  }

  @override
  String get sayBought => 'Bought';

  @override
  String get sayNotBought => 'Not bought';

  @override
  String get sayPleaseBuy => 'Please buy';

  @override
  String get sayIWillBuy => 'I\'ll buy it';

  @override
  String get sayBuyOnSale => 'Buy if on sale';

  @override
  String get enterMyOwn => 'Enter my own';

  @override
  String get message => 'Message';

  @override
  String get enterMessage => 'Enter a message';

  @override
  String get tellSend => 'Send';

  @override
  String get dontTell => 'Don\'t tell';

  @override
  String get notTold => 'Nobody is notified';

  @override
  String toldCount(int n) {
    return 'Notified: $n';
  }

  @override
  String tripSentCount(int n) {
    return 'Sent: $n';
  }

  @override
  String get dialogDone => 'Done';

  @override
  String get howMany => 'How many';

  @override
  String get weight => 'Weight';

  @override
  String get volume => 'Volume';

  @override
  String get ofOneItem => 'of one item';

  @override
  String get notSet => 'Not set';

  @override
  String piecesShort(int n) {
    return '$n pcs';
  }

  @override
  String get photoAdded => 'Photo added';

  @override
  String get photoReplaced => 'Photo replaced';

  @override
  String get camera => 'Camera';

  @override
  String get microphone => 'Microphone';

  @override
  String get finishRecording => 'Finish recording';

  @override
  String get cancelRecording => 'Cancel recording';

  @override
  String get microphoneDenied => 'No access to the microphone';

  @override
  String get nothingHeard => 'Nothing heard';

  @override
  String get recognize => 'Recognize';

  @override
  String get recognizing => 'Recognizing…';

  @override
  String get couldntRecognizePhoto => 'Couldn\'t recognize the photo';

  @override
  String get couldntRecognizeVoice => 'Couldn\'t recognize the recording';

  @override
  String limitTryIn(String time) {
    return 'Limit reached. Try again in $time.';
  }

  @override
  String get limitTryLater => 'Limit reached. Try again later.';

  @override
  String foundCount(int n) {
    return 'Found $n';
  }

  @override
  String get chooseName => 'Choose name';

  @override
  String get newMark => 'New';

  @override
  String get skip => 'Skip';

  @override
  String get selectProduct => 'Select';

  @override
  String get selectAll => 'Select all';

  @override
  String selectedCount(int n) {
    return 'Selected · $n';
  }

  @override
  String skippedCount(int n) {
    return 'Skipped · $n';
  }

  @override
  String get swipeLeftToSkip => 'Swipe left to skip';

  @override
  String get swipeRightToSelect => 'Swipe right to select';

  @override
  String get addToPlan => 'Add to plan';

  @override
  String addCountToPlan(int n) {
    return 'Add $n to plan';
  }

  @override
  String get mark => 'Mark';

  @override
  String markCount(int n) {
    return 'Mark $n';
  }

  @override
  String get answerNo => 'No';

  @override
  String markedBy(String name) {
    return 'Marked by $name';
  }

  @override
  String get inTheList => 'In the list';

  @override
  String get groupsTitle => 'Groups';

  @override
  String get notifications => 'Notifications';

  @override
  String get backToMenu => 'Back to menu';

  @override
  String get addTemplate => 'Add template';

  @override
  String get templatesTitle => 'Templates';

  @override
  String get currentPlan => 'Current plan';

  @override
  String get recentPurchases => 'Recent purchases';

  @override
  String get inTemplates => 'In templates';

  @override
  String get unread => 'Unread';

  @override
  String get moveRowUp => 'Move up';

  @override
  String get moveRowDown => 'Move down';

  @override
  String get rowActions => 'Actions';

  @override
  String get showAllProducts => 'Show All products';

  @override
  String get showPlan => 'Show Plan';

  @override
  String get rowMarked => 'Marked';

  @override
  String get noTemplates => 'No templates yet';

  @override
  String get aiModel => 'Model';

  @override
  String get onePiece => '1 pc';
}
