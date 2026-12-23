import 'package:flutter/widgets.dart';

import '../domain/models/group.dart';
import '../domain/models/user_profile.dart';
import 'app_localizations.dart';
import 'app_localizations_en.dart';

export 'app_localizations.dart';

extension L10nContext on BuildContext {
  /// The texts of the current language; English where no delegate is installed (a
  /// test app without the delegates).
  AppLocalizations get l10n =>
      Localizations.of<AppLocalizations>(this, AppLocalizations) ??
      AppLocalizationsEn();
}

/// Names the app itself gives are stored in English and shown in the current language.
extension GivenNames on AppLocalizations {
  String groupLabel(Group group) => group.personal ? personalList : group.name;

  String userLabel(String name) => name == unnamedUser ? member : name;
}
