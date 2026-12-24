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
  String get delete => 'Видалити';

  @override
  String get undo => 'Відмінити';

  @override
  String get add => 'Додати';

  @override
  String get nameHint => 'Ім’я';

  @override
  String get productNameHint => 'Назва';

  @override
  String get save => 'Зберегти';

  @override
  String get continueLabel => 'Продовжити';

  @override
  String get create => 'Створити';

  @override
  String get join => 'Вступити';

  @override
  String get rename => 'Перейменувати';

  @override
  String get rowRename => 'Назва';

  @override
  String get remove => 'Прибрати';

  @override
  String get system => 'Як на телефоні';

  @override
  String get offline => 'Офлайн';

  @override
  String get failedToLoad => 'Не вдалося завантажити';

  @override
  String get personalList => 'Мій список';

  @override
  String get member => 'Учасник';

  @override
  String get owner => 'Власник';

  @override
  String get you => 'Ви';

  @override
  String get inviteCode => 'Код запрошення';

  @override
  String get copyCode => 'Скопіювати код';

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
  String get keepMember => 'Скасувати';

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
  String get deleteGroupBody => 'Списки та плани зникнуть у всіх.';

  @override
  String get keepGroup => 'Скасувати';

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
  String doneCount(int n) {
    return 'Куплено: $n';
  }

  @override
  String get couldntSave => 'Не вдалося зберегти, спробуйте ще раз';

  @override
  String get done => 'Покупки зроблено';

  @override
  String get notify => 'Попросити купити';

  @override
  String get select => 'Що купити';

  @override
  String get menu => 'Меню';

  @override
  String get menuUpdateAvailable => 'Меню, є оновлення';

  @override
  String get sort => 'Сортувати';

  @override
  String get templates => 'Шаблони';

  @override
  String get settings => 'Налаштування';

  @override
  String get signInWithGoogle => 'Увійти через Google';

  @override
  String get continueWithoutAccount => 'Продовжити без входу';

  @override
  String enterNameLength(int max) {
    return 'Введіть від 1 до $max символів';
  }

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
  String secondsShort(int n) {
    return '$n с';
  }

  @override
  String minutesShort(int n) {
    return '$n хв';
  }

  @override
  String get signOut => 'Вийти';

  @override
  String get deleteAccount => 'Видалити акаунт';

  @override
  String get failedSignOut => 'Не вдалося вийти';

  @override
  String get deleteAccountTitle => 'Видалити акаунт?';

  @override
  String get deleteAccountBody =>
      'Ви вийдете з усіх груп, а ваші дані буде видалено назавжди.';

  @override
  String get keepAccount => 'Скасувати';

  @override
  String get couldntConfirm => 'Не вдалося підтвердити. Спробуйте ще раз.';

  @override
  String get failedDeleteAccount => 'Не вдалося видалити акаунт';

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
  String get joinGroup => 'Вступити в групу';

  @override
  String get codeHint => 'Код';

  @override
  String get renameGroup => 'Перейменувати групу';

  @override
  String get groupSettings => 'Налаштування групи';

  @override
  String get deleted => 'Видалено';

  @override
  String get couldntSignIn => 'Не вдалося увійти';

  @override
  String get signInToUseGroups => 'Для груп потрібен вхід';

  @override
  String get notNow => 'Не зараз';

  @override
  String get signIn => 'Увійти';

  @override
  String get sortAlphabetical => 'За алфавітом';

  @override
  String get sortFrequent => 'За частотою покупок';

  @override
  String get sortRecent => 'За датою покупки';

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
  String get nameTaken => 'Уже є в списку';

  @override
  String get archive => 'Архів';

  @override
  String get restore => 'Відновити';

  @override
  String get photoTooltip => 'Фото';

  @override
  String get couldntSavePhoto => 'Не вдалося зберегти фото';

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
  String get tryAgain => 'Повторити';

  @override
  String get changeKey => 'Змінити ключ';

  @override
  String get couldntOpenPhoto => 'Не вдалося відкрити фото';

  @override
  String get retakePhoto => 'Перезняти';

  @override
  String receiptIsThisYour(String name) {
    return 'Це $name?';
  }

  @override
  String get receiptYes => 'Так';

  @override
  String apiKeyRejected(String provider) {
    return '$provider не прийняв ключ';
  }

  @override
  String get accountId => 'ID акаунта';

  @override
  String get invalidAccountId => 'Це не схоже на ID акаунта';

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
  String get allProducts => 'Усі продукти';

  @override
  String get newProduct => 'Новий продукт';

  @override
  String get alreadyInPlan => 'Уже в плані';

  @override
  String get planEmpty => 'Купувати нічого';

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
  String groupAsksOnSale(int n, String names) {
    String _temp0 = intl.Intl.pluralLogic(
      n,
      locale: localeName,
      other: '$names: купіть, якщо є знижка',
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
  String groupDidNotBuy(String name) {
    return '$name: не куплено';
  }

  @override
  String get groupStillToBuy => 'Ще купити';

  @override
  String stripMarked(String name) {
    return '$name: відмічено';
  }

  @override
  String get stripYouMarked => 'Ви відмітили';

  @override
  String stripBought(String name) {
    return '$name: куплено';
  }

  @override
  String get hide => 'Сховати';

  @override
  String markedIt(String name) {
    return '$name: відмічено';
  }

  @override
  String get markToo => 'Відмітити теж';

  @override
  String get markAll => 'Відмітити все';

  @override
  String get unmarkAll => 'Зняти всі відмітки';

  @override
  String get tellTheGroup => 'Повідомити групу';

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
  String get sayBought => 'Куплено';

  @override
  String get sayNotBought => 'Не куплено';

  @override
  String get sayPleaseBuy => 'Купіть, будь ласка';

  @override
  String get sayIWillBuy => 'Я куплю';

  @override
  String get sayBuyOnSale => 'Купіть, якщо є знижка';

  @override
  String get enterMyOwn => 'Свій варіант';

  @override
  String get message => 'Повідомлення';

  @override
  String get enterMessage => 'Введіть повідомлення';

  @override
  String get tellSend => 'Надіслати';

  @override
  String get dontTell => 'Не повідомляти';

  @override
  String get notTold => 'Нікого не повідомлено';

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
  String get nothingHeard => 'Нічого не чути';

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
  String foundCount(int n) {
    return 'Знайдено: $n';
  }

  @override
  String get chooseName => 'Виберіть назву';

  @override
  String get newMark => 'Нове';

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
  String get addToPlan => 'У план';

  @override
  String addCountToPlan(int n) {
    return 'У план: $n';
  }

  @override
  String get mark => 'Відмітити';

  @override
  String markCount(int n) {
    return 'Відмітити: $n';
  }

  @override
  String get answerNo => 'Ні';

  @override
  String markedBy(String name) {
    return '$name: відмічено';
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
  String get unread => 'Непрочитане';

  @override
  String get moveRowUp => 'Перемістити вгору';

  @override
  String get moveRowDown => 'Перемістити вниз';

  @override
  String get rowActions => 'Дії';

  @override
  String get showAllProducts => 'Показати всі продукти';

  @override
  String get showPlan => 'Показати план';

  @override
  String get rowMarked => 'Відмічено';

  @override
  String get noTemplates => 'Ще немає шаблонів';

  @override
  String get aiModel => 'Модель';

  @override
  String get onePiece => '1 шт';
}
