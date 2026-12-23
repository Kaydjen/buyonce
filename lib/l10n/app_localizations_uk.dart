// ignore: unused_import
import 'package:intl/intl.dart' as intl;

import 'app_localizations.dart';

// ignore_for_file: type=lint

/// The translations for Ukrainian (`uk`).
class AppLocalizationsUk extends AppLocalizations {
  AppLocalizationsUk([String locale = 'uk']) : super(locale);

  @override
  String get cancel => 'Скасувати';

  @override
  String get retry => 'Повторити';

  @override
  String get tabPlan => 'План';

  @override
  String get tabShop => 'Магазин';

  @override
  String get delete => 'Видалити';

  @override
  String get undo => 'Відмінити';

  @override
  String get add => 'Додати';

  @override
  String get nameHint => 'Ім’я';

  @override
  String get search => 'Пошук';

  @override
  String get save => 'Зберегти';

  @override
  String get continueLabel => 'Продовжити';

  @override
  String get create => 'Створити';

  @override
  String get join => 'Приєднатися';

  @override
  String get rename => 'Перейменувати';

  @override
  String get remove => 'Прибрати';

  @override
  String get system => 'Системна';

  @override
  String get offline => 'Офлайн';

  @override
  String get failedToLoad => 'Не вдалося завантажити';

  @override
  String get addProductsTitle => 'Додати продукти';

  @override
  String addCount(int count) {
    return 'Додати $count';
  }

  @override
  String removeProductTooltip(String name) {
    return 'Прибрати $name';
  }

  @override
  String get members => 'Учасники';

  @override
  String get owner => 'Власник';

  @override
  String get you => 'Ви';

  @override
  String get inviteCode => 'Код запрошення';

  @override
  String get copyCode => 'Скопіювати код';

  @override
  String get muteNotifications => 'Вимкнути сповіщення';

  @override
  String get leaveGroup => 'Вийти з групи';

  @override
  String get deleteGroup => 'Видалити групу';

  @override
  String get codeCopied => 'Код скопійовано';

  @override
  String removeMemberTitle(String name) {
    return 'Прибрати учасника $name?';
  }

  @override
  String removeMemberBody(String name, String group) {
    return '$name більше не бачитиме групу «$group».';
  }

  @override
  String removeMemberConfirm(String name) {
    return 'Прибрати $name';
  }

  @override
  String keepMember(String name) {
    return 'Залишити $name';
  }

  @override
  String leaveGroupTitle(String group) {
    return 'Вийти з групи «$group»?';
  }

  @override
  String get leaveGroupBody => 'Ви більше не бачитимете її списки.';

  @override
  String get stay => 'Залишитися';

  @override
  String deleteGroupTitle(String group) {
    return 'Видалити групу «$group»?';
  }

  @override
  String get deleteGroupBody => 'Її списки та плани буде видалено для всіх.';

  @override
  String get keepGroup => 'Залишити групу';

  @override
  String get history => 'Історія';

  @override
  String get noPurchasesYet => 'Покупок ще немає';

  @override
  String get historyTotal => 'Разом';

  @override
  String historySaved(String amount) {
    return 'Зекономлено $amount';
  }

  @override
  String get today => 'Сьогодні';

  @override
  String get yesterday => 'Вчора';

  @override
  String addedCount(int n) {
    return 'Додано: $n';
  }

  @override
  String markedCount(int n) {
    return 'Відмічено: $n';
  }

  @override
  String sentCount(int n) {
    return 'Повідомлено: $n';
  }

  @override
  String doneCount(int n) {
    return 'Куплено: $n';
  }

  @override
  String notifiedCount(int n) {
    return 'Попросили: $n';
  }

  @override
  String get couldntSave => 'Не вдалося зберегти, спробуйте ще раз';

  @override
  String get send => 'Повідомити про покупки';

  @override
  String get done => 'Покупки зроблено';

  @override
  String get notify => 'Попросити купити';

  @override
  String get toBuy => 'Треба купити';

  @override
  String get toBuyWord => 'до купівлі';

  @override
  String get frequent => 'Часті';

  @override
  String get select => 'Що купити';

  @override
  String addQuery(String query) {
    return 'Додати «$query»';
  }

  @override
  String get find => 'Знайти';

  @override
  String get closeSearch => 'Закрити пошук';

  @override
  String shoppingTaken(String name, int n) {
    String _temp0 = intl.Intl.pluralLogic(
      n,
      locale: localeName,
      other: '$n товару',
      many: '$n товарів',
      few: '$n товари',
      one: '$n товар',
    );
    return '$name зараз у магазині. Відмічено: $_temp0';
  }

  @override
  String get menu => 'Меню';

  @override
  String get menuUpdateAvailable => 'Меню, є оновлення';

  @override
  String get sort => 'Сортувати';

  @override
  String get templates => 'Збережені списки';

  @override
  String get settings => 'Налаштування';

  @override
  String get newLabel => 'Нові товари';

  @override
  String newBy(String authors) {
    return 'Нове від: $authors';
  }

  @override
  String get markAll => 'Відмітити всі';

  @override
  String alreadyBoughtBy(String name) {
    return 'Це вже куплено: $name';
  }

  @override
  String get youAlreadyBought => 'Ви вже купили це';

  @override
  String get signInWithGoogle => 'Увійти через Google';

  @override
  String get continueWithoutAccount => 'Продовжити без входу';

  @override
  String enterNameLength(int max) {
    return 'Введіть від 1 до $max символів';
  }

  @override
  String get sending => 'Повідомлення';

  @override
  String get autoSend => 'Повідомляти автоматично';

  @override
  String get sendAfter => 'Повідомити через';

  @override
  String get theme => 'Тема';

  @override
  String get light => 'Світла';

  @override
  String get dark => 'Темна';

  @override
  String get textSize => 'Розмір тексту';

  @override
  String get language => 'Мова';

  @override
  String get account => 'Обліковий запис';

  @override
  String get about => 'Про застосунок';

  @override
  String secondsShort(int n) {
    return '$n с';
  }

  @override
  String minutesShort(int n) {
    return '$n хв';
  }

  @override
  String get googleAccount => 'Обліковий запис Google';

  @override
  String get signOut => 'Вийти';

  @override
  String get deleteAccount => 'Видалити обліковий запис';

  @override
  String get failedSignOut => 'Не вдалося вийти';

  @override
  String get deleteAccountTitle => 'Видалити обліковий запис?';

  @override
  String get deleteAccountBody =>
      'Ви вийдете з усіх груп, а ваші дані буде видалено. Це неможливо скасувати.';

  @override
  String get keepAccount => 'Залишити обліковий запис';

  @override
  String get couldntConfirm => 'Не вдалося підтвердити. Спробуйте ще раз.';

  @override
  String get failedDeleteAccount => 'Не вдалося видалити обліковий запис';

  @override
  String autoInSeconds(int n) {
    return 'Надішлеться через $n с';
  }

  @override
  String autoInMinutes(int n) {
    return 'Надішлеться через $n хв';
  }

  @override
  String autoAt(String time) {
    return 'Надішлеться о $time';
  }

  @override
  String get enterName => 'Введіть назву';

  @override
  String get noGroupWithCode => 'Групи з таким кодом немає';

  @override
  String get groupFull => 'Ця група заповнена';

  @override
  String get noConnection => 'Немає з’єднання';

  @override
  String get somethingWrong => 'Щось пішло не так';

  @override
  String get newGroup => 'Нова група';

  @override
  String get groupNameHint => 'Назва групи';

  @override
  String get joinGroup => 'Приєднатися до групи';

  @override
  String get codeHint => 'Код';

  @override
  String get renameGroup => 'Перейменувати групу';

  @override
  String get groupSettings => 'Налаштування групи';

  @override
  String noticeBought(String name, String items) {
    return '$name: куплено $items';
  }

  @override
  String noticeNeeded(String name, String items) {
    return '$name: потрібно $items';
  }

  @override
  String get recent => 'Останні';

  @override
  String get deleted => 'Видалені';

  @override
  String get pin => 'Зробити шаблоном';

  @override
  String get unpin => 'Прибрати з шаблонів';

  @override
  String get couldntSignIn => 'Не вдалося увійти';

  @override
  String get signInToUseGroups => 'Увійдіть, щоб користуватися групами';

  @override
  String get notNow => 'Не зараз';

  @override
  String get signIn => 'Увійти';

  @override
  String get sortAlphabetical => 'За алфавітом';

  @override
  String get sortFrequent => 'Найчастіші';

  @override
  String get sortRecent => 'Нещодавно куплені';

  @override
  String get licenses => 'Ліцензії';

  @override
  String get version => 'Версія';

  @override
  String updateTo(String version) {
    return 'Оновити до $version';
  }

  @override
  String get ai => 'ШІ';

  @override
  String productDeleted(String name) {
    return 'Видалено: $name';
  }

  @override
  String get nameTaken => 'Вже є в списку';

  @override
  String get moveProduct => 'Перемістити';

  @override
  String get archive => 'Архів';

  @override
  String get restore => 'Відновити';

  @override
  String get photoTooltip => 'Фото';

  @override
  String get couldntSavePhoto => 'Не вдалося зберегти фото';

  @override
  String modelLimitReached(String model) {
    return '$model: ліміт вичерпано';
  }

  @override
  String get allModelsLimited => 'Ліміти всіх моделей вичерпано';

  @override
  String get couldntNameItem => 'Не вдалося назвати предмет';

  @override
  String get scanReceiptTooltip => 'Сканувати чек';

  @override
  String get readReceipt => 'Прочитати';

  @override
  String get cameraDenied => 'Немає доступу до камери';

  @override
  String get cameraUnavailable => 'Камера недоступна';

  @override
  String get cameraLamp => 'Ліхтарик';

  @override
  String get cameraShoot => 'Зробити фото';

  @override
  String get cameraGallery => 'Галерея';

  @override
  String get closeCamera => 'Закрити';

  @override
  String get allowAccess => 'Дати доступ';

  @override
  String get openGallery => 'Відкрити галерею';

  @override
  String get tryAgain => 'Спробувати ще раз';

  @override
  String get changeKey => 'Змінити ключ';

  @override
  String get couldntOpenPhoto => 'Не вдалося відкрити фото';

  @override
  String readingReceipt(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Читаю чеки…',
      one: 'Читаю чек…',
    );
    return '$_temp0';
  }

  @override
  String get stillReading => 'Ще читаю, зачекайте';

  @override
  String get discardPhotos => 'Викинути фото?';

  @override
  String get discard => 'Викинути';

  @override
  String get readingLimitReached => 'Ліміт читання вичерпано';

  @override
  String get retakePhoto => 'Перезняти';

  @override
  String receiptPhotoSlot(int n) {
    return 'Фото $n';
  }

  @override
  String get couldntReadReceipt => 'Не вдалося прочитати чек';

  @override
  String get receiptTitle => 'Чек';

  @override
  String get receiptNoneOfThese => 'Жоден з цих';

  @override
  String get receiptViewTooltip => 'Фото чека';

  @override
  String receiptCheckItems(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count товару',
      many: '$count товарів',
      few: '$count товари',
      one: '$count товар',
    );
    return 'Перевірте $_temp0';
  }

  @override
  String receiptIsThisYour(String name) {
    return 'Це $name?';
  }

  @override
  String get receiptNoOther => 'Ні, інше';

  @override
  String get receiptYes => 'Так';

  @override
  String receiptOtherAnswer(String name) {
    return 'Інше: $name';
  }

  @override
  String get receiptNotOnList => 'Немає в списку';

  @override
  String get receiptAllYes => 'Усі так';

  @override
  String get receiptNext => 'Далі';

  @override
  String get receiptLeaveTitle => 'Вийти без відмітки?';

  @override
  String get receiptLeave => 'Вийти';

  @override
  String get receiptFoundTitle => 'Знайдено в чеку';

  @override
  String get receiptAlreadyMarked => 'Вже відмічено купленими';

  @override
  String get receiptAddsNew => 'Нові товари додадуться до списку';

  @override
  String get receiptFromList => 'Знайомі товари';

  @override
  String get receiptNotFromList => 'Нові товари';

  @override
  String receiptOfCount(int ticked, int total) {
    return '$ticked з $total';
  }

  @override
  String markAsBought(int count) {
    return 'Відмітити купленими: $count';
  }

  @override
  String get nothingToMark => 'Нічого відмічати';

  @override
  String get couldntMark => 'Не вдалося відмітити';

  @override
  String apiKeyRejected(String provider) {
    return '$provider не прийняв ключ API';
  }

  @override
  String get accountId => 'ID облікового запису';

  @override
  String get invalidAccountId => 'Це не схоже на ID облікового запису';

  @override
  String get reset => 'Скинути';

  @override
  String get apiKey => 'Ключ API';

  @override
  String get invalidApiKey => 'Це не схоже на ключ API';

  @override
  String get download => 'Завантажити';

  @override
  String get install => 'Встановити';

  @override
  String get amount => 'Кількість';

  @override
  String get amountMore => 'Більше';

  @override
  String get amountLess => 'Менше';

  @override
  String amountCount(int count) {
    return 'x$count';
  }

  @override
  String get unitKg => 'кг';

  @override
  String get unitG => 'г';

  @override
  String get unitL => 'л';

  @override
  String get unitMl => 'мл';

  @override
  String get unitWeight => 'кг/г';

  @override
  String get unitVolume => 'л/мл';

  @override
  String get allProducts => 'Усі продукти';

  @override
  String get newProduct => 'Новий продукт';

  @override
  String get alreadyInPlan => 'Вже в плані';

  @override
  String get planEmpty => 'Нічого купувати';

  @override
  String get allProductsEmpty => 'Продуктів ще немає';

  @override
  String get moveToPlan => 'Перенести в план';

  @override
  String get moveToAllProducts => 'Перенести в усі продукти';

  @override
  String groupAsksToBuy(int n, String names) {
    String _temp0 = intl.Intl.pluralLogic(
      n,
      locale: localeName,
      other: '$names просять купити',
      one: '$names просить купити',
    );
    return '$_temp0';
  }

  @override
  String groupOwnText(String name, String text) {
    return '$name: $text';
  }

  @override
  String groupWillBuy(String name) {
    return '$name купить';
  }

  @override
  String get groupYouWillBuy => 'Ви купите';

  @override
  String get groupStillToBuy => 'Ще купити';

  @override
  String stripShopping(String name) {
    return '$name в магазині, вже взято';
  }

  @override
  String stripBought(String name) {
    return '$name: куплено';
  }

  @override
  String get hide => 'Сховати';

  @override
  String alreadyTookIt(String name) {
    return '$name: вже взято';
  }

  @override
  String get buyToo => 'Купити теж';

  @override
  String get tellTheGroup => 'Сказати групі';

  @override
  String tellProducts(int n, String names) {
    String _temp0 = intl.Intl.pluralLogic(
      n,
      locale: localeName,
      other: '$n продукту',
      many: '$n продуктів',
      few: '$n продукти',
      one: '$n продукт',
    );
    return '$_temp0: $names';
  }

  @override
  String get sayPleaseBuy => 'Купіть, будь ласка';

  @override
  String get sayIWillBuy => 'Я куплю';

  @override
  String get enterMyOwn => 'Ввести своє';

  @override
  String get message => 'Повідомлення';

  @override
  String get enterMessage => 'Введіть повідомлення';

  @override
  String get tellSend => 'Надіслати';

  @override
  String toldCount(int n) {
    return 'Повідомлено: $n';
  }

  @override
  String tripSentCount(int n) {
    return 'Надіслано: $n';
  }

  @override
  String get dialogDone => 'Готово';

  @override
  String get howMany => 'Скільки';

  @override
  String get weight => 'Вага';

  @override
  String get volume => 'Об’єм';

  @override
  String get ofOneItem => 'однієї штуки';

  @override
  String get notSet => 'Не вказано';

  @override
  String piecesShort(int n) {
    return '$n шт';
  }

  @override
  String get photoAdded => 'Фото додано';

  @override
  String get photoReplaced => 'Фото замінено';

  @override
  String get camera => 'Камера';

  @override
  String get microphone => 'Мікрофон';

  @override
  String get finishRecording => 'Завершити запис';

  @override
  String get cancelRecording => 'Скасувати запис';

  @override
  String get microphoneDenied => 'Немає доступу до мікрофона';

  @override
  String get nothingHeard => 'Нічого не почуто';

  @override
  String get recognize => 'Розпізнати';

  @override
  String get recognizing => 'Розпізнаю…';

  @override
  String get couldntRecognizePhoto => 'Не вдалося розпізнати фото';

  @override
  String get couldntRecognizeVoice => 'Не вдалося розпізнати запис';

  @override
  String limitTryIn(String time) {
    return 'Ліміт вичерпано. Спробуйте через $time.';
  }

  @override
  String get limitTryLater => 'Ліміт вичерпано. Спробуйте пізніше.';

  @override
  String get apiKeyNeeded => 'Додайте ключ API';

  @override
  String foundCount(int n) {
    return 'Знайдено $n';
  }

  @override
  String get chooseName => 'Виберіть назву';

  @override
  String get newMark => 'Новий';

  @override
  String get skip => 'Пропустити';

  @override
  String get selectProduct => 'Вибрати';

  @override
  String get selectAll => 'Вибрати всі';

  @override
  String selectedCount(int n) {
    return 'Вибрано · $n';
  }

  @override
  String skippedCount(int n) {
    return 'Пропущено · $n';
  }

  @override
  String get swipeLeftToSkip => 'Проведіть ліворуч, щоб пропустити';

  @override
  String get swipeRightToSelect => 'Проведіть праворуч, щоб вибрати';

  @override
  String get addToPlan => 'Додати в план';

  @override
  String addCountToPlan(int n) {
    return 'Додати в план: $n';
  }

  @override
  String get markBought => 'Відмітити купленим';

  @override
  String markCountBought(int n) {
    return 'Відмітити купленими: $n';
  }

  @override
  String get answerNo => 'Ні';

  @override
  String boughtBy(String name) {
    return 'Куплено: $name';
  }

  @override
  String get inTheList => 'У списку';

  @override
  String get groupsTitle => 'Групи';

  @override
  String get notifications => 'Сповіщення';

  @override
  String get backToMenu => 'Назад до меню';

  @override
  String get addTemplate => 'Додати шаблон';

  @override
  String get templatesTitle => 'Шаблони';

  @override
  String get currentPlan => 'Поточний план';

  @override
  String get recentPurchases => 'Останні покупки';

  @override
  String get inTemplates => 'У шаблонах';

  @override
  String get updateAvailable => 'Є оновлення';

  @override
  String get unread => 'Непрочитане';

  @override
  String get moveRowUp => 'Перемістити вгору';

  @override
  String get moveRowDown => 'Перемістити вниз';

  @override
  String get rowActions => 'Дії';

  @override
  String get showAllProducts => 'Показати всі товари';

  @override
  String get showPlan => 'Показати план';

  @override
  String get rowBought => 'Куплено';

  @override
  String get noTemplates => 'Ще немає шаблонів';

  @override
  String get aiModel => 'Модель';

  @override
  String get onePiece => '1 шт';
}
