import 'dart:async';
import 'dart:ui';

import 'package:buyonce/core/utils/result.dart';
import 'package:buyonce/data/repositories/account_repository.dart';
import 'package:buyonce/data/services/account_service.dart';
import 'package:buyonce/data/services/in_memory_account_service.dart';
import 'package:buyonce/data/services/push_service.dart';
import 'package:buyonce/data/services/service_providers.dart';
import 'package:buyonce/domain/models/account.dart';
import 'package:buyonce/domain/models/app_settings.dart';
import 'package:buyonce/presentation/view_models/groups/groups_view_model.dart';
import 'package:buyonce/presentation/view_models/settings/settings_view_model.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

class _Push implements PushService {
  final calls = <String>[];
  @override
  Stream<String> get openedGroupIds => const Stream.empty();
  @override
  Future<void> register(String userId, String language) async =>
      calls.add('register $userId $language');
  @override
  Future<void> unregister(String userId) async =>
      calls.add('unregister $userId');
}

class _Real implements AccountService {
  final changes = StreamController<String?>.broadcast();
  @override
  String? signedInUserId;
  @override
  Stream<String?> get signedInUserIdChanges => changes.stream;
  @override
  Future<Result<Account?>> getAccount(String userId) async => const Ok(null);
  @override
  Future<Result<Account>> signIn(String userId) async =>
      const Failure(AccountError.signInFailed);
  @override
  Future<Result<void>> signOut(String userId) async => const Ok(null);
  @override
  Future<Result<void>> reauthenticate(String userId) async => const Ok(null);
  @override
  Future<Result<void>> deleteAccount(String userId) async => const Ok(null);
}

void main() {
  test('the token is registered for the signed-in user only', () async {
    final push = _Push();
    final real = _Real()..signedInUserId = 'uid-1';
    final container = ProviderContainer(
      overrides: [
        realAccountServiceProvider.overrideWithValue(real),
        realPushServiceProvider.overrideWithValue(push),
      ],
    );
    addTearDown(container.dispose);

    container.listen(pushRegistrationProvider, (_, _) {});
    expect(push.calls, ['register uid-1 en']);

    real.signedInUserId = null;
    real.changes.add(null);
    await Future<void>.delayed(Duration.zero);
    expect(push.calls, [
      'register uid-1 en',
    ]); // nobody signed in: nothing to save
  });

  test('without a push service nothing happens', () {
    final container = ProviderContainer(
      overrides: [
        realAccountServiceProvider.overrideWithValue(
          _Real()..signedInUserId = 'uid-1',
        ),
      ],
    );
    addTearDown(container.dispose);
    container.listen(pushRegistrationProvider, (_, _) {});
  });

  test('sign-out and account deletion remove the token first', () async {
    final push = _Push();
    final real = _Real()..signedInUserId = 'uid-1';
    final repository = AccountRepository(
      InMemoryAccountService(seed: false),
      real,
      push,
    );

    await repository.signOut('me');
    await repository.deleteAccount('me');
    await repository.signOut('partner'); // a fake user has no token

    expect(push.calls, ['unregister uid-1', 'unregister uid-1']);
  });

  test('the push language follows the app choice, System the phone', () {
    const uk = Locale('uk', 'UA');
    const de = Locale('de');
    expect(pushLanguage(LanguageChoice.uk, de), 'uk');
    expect(pushLanguage(LanguageChoice.en, uk), 'en');
    expect(pushLanguage(LanguageChoice.system, uk), 'uk');
    expect(pushLanguage(LanguageChoice.system, de), 'en');
  });

  test(
    'a changed language setting registers again with the new language',
    () async {
      final push = _Push();
      final container = ProviderContainer(
        overrides: [
          realAccountServiceProvider.overrideWithValue(
            _Real()..signedInUserId = 'uid-1',
          ),
          realPushServiceProvider.overrideWithValue(push),
        ],
      );
      addTearDown(container.dispose);
      container.listen(pushRegistrationProvider, (_, _) {});
      await Future<void>.delayed(Duration.zero); // the stored settings load
      await Future<void>.delayed(const Duration(milliseconds: 50));
      push.calls.clear();

      await container
          .read(settingsProvider.notifier)
          .setLanguage(LanguageChoice.uk);
      await Future<void>.delayed(Duration.zero);
      expect(push.calls, ['register uid-1 uk']);
    },
  );
}
