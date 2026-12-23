import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lnu_elytra/models/endpoint.dart';
import 'package:lnu_elytra/services/login_store.dart';
import 'package:lnu_elytra/services/session.dart';
import 'package:lnu_elytra/src/rust/third_party/lnu_elytra/flutter.dart';
import 'package:lnu_elytra/views/login/login_page.dart';

class _Client extends Fake implements FClient {
  final requests = <(String, String)>[];
  String? endpoint;
  String? cookie;
  String account = 'student';
  bool fail = false;

  Future<FClient> create({required String backend}) async {
    endpoint = backend;
    return this;
  }

  @override
  Future<String> login({
    required String username,
    required String password,
  }) async {
    requests.add((username, password));
    if (fail) throw const FError(kind: FErrorKind.loginFailed, error: '登录失败');
    return account;
  }

  @override
  Future<String> checkLogin() async => account;

  @override
  Future<void> insertCookies({required String cookies}) async =>
      cookie = cookies;
}

void main() {
  const saved = SavedLogin(
    endpoint: Endpoint('自定义', 'https://example.org/custom'),
    username: 'student',
    password: ' password ',
    account: 'student',
    autoLogin: true,
  );
  late LoginStore store;
  late _Client client;

  setUp(() {
    FlutterSecureStorage.setMockInitialValues({});
    store = LoginStore();
    client = _Client();
  });
  tearDown(session.logout);

  Future<void> showLogin(WidgetTester tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: LoginPage(store: store, createClient: client.create),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
  }

  Future<void> tap(WidgetTester tester, String label) async {
    await tester.tap(find.text(label));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
  }

  List<bool?> options(WidgetTester tester) => tester
      .widgetList<CheckboxListTile>(find.byType(CheckboxListTile))
      .map((tile) => tile.value)
      .toList();

  String field(WidgetTester tester, int index) => tester
      .widget<TextField>(find.byType(TextField).at(index))
      .controller!
      .text;

  testWidgets('options are opt-in and auto login requires remembering', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(360, 700));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await showLogin(tester);
    expect(options(tester), [false, false]);
    await tap(tester, '自动登录');
    expect(options(tester), [true, true]);
    await tap(tester, '记住密码');
    expect(options(tester), [false, false]);
    expect(await store.read(), isNull);
  });

  testWidgets('only a verified and confirmed password login is saved', (
    tester,
  ) async {
    await showLogin(tester);
    await tester.enterText(find.byType(TextField).first, ' student ');
    await tester.enterText(find.byType(TextField).last, saved.password);
    await tap(tester, '自动登录');
    await tap(tester, '登录');
    expect(await store.read(), isNull);
    await tap(tester, '取消');
    expect(session.isLoggedIn, isFalse);
    expect(await store.read(), isNull);
    await tap(tester, '登录');
    await tap(tester, '确认');
    final login = (await store.read())!;
    expect(login.username, 'student');
    expect(login.password, saved.password);
    expect(login.account, client.account);
    expect(login.endpoint.url, kPresetEndpoints.first.url);
    expect(login.autoLogin, isTrue);
    expect(session.client, client);
  });

  testWidgets(
    'remember only fills the form and clearing takes effect immediately',
    (tester) async {
      await store.save(saved.withoutAutoLogin());
      await showLogin(tester);
      expect(field(tester, 0), saved.username);
      expect(field(tester, 1), saved.password);
      expect(options(tester), [true, false]);
      expect(client.requests, isEmpty);
      await tap(tester, '记住密码');
      expect(await store.read(), isNull);
    },
  );

  testWidgets('auto login uses the confirmed server once, even after logout', (
    tester,
  ) async {
    await store.save(saved);
    await showLogin(tester);
    expect(client.endpoint, saved.endpoint.url);
    expect(client.requests, [(saved.username, saved.password)]);
    expect(session.isLoggedIn, isTrue);
    expect(find.byType(AlertDialog), findsNothing);
    await tester.pumpWidget(const SizedBox());
    session.logout();
    await showLogin(tester);
    expect(session.isLoggedIn, isFalse);
    expect(client.requests, hasLength(1));
    await tap(tester, '自动登录');
    expect((await store.read())!.autoLogin, isFalse);
    expect(options(tester), [true, false]);
  });

  testWidgets('changed account requires confirmation before auto login', (
    tester,
  ) async {
    await store.save(saved);
    client.account = 'other';
    await showLogin(tester);
    expect(find.text('确认登录账号'), findsOneWidget);
    await tap(tester, '取消');
    expect(session.isLoggedIn, isFalse);
    expect((await store.read())!.account, saved.account);
  });

  testWidgets('failed auto login leaves the form editable and does not retry', (
    tester,
  ) async {
    await store.save(saved);
    client.fail = true;
    await showLogin(tester);
    await tester.pumpAndSettle();
    expect(client.requests, hasLength(1));
    expect(session.isLoggedIn, isFalse);
    expect(
      tester.widget<TextField>(find.byType(TextField).last).enabled,
      isTrue,
    );
    await tester.enterText(find.byType(TextField).first, 'other');
    expect(field(tester, 1), isEmpty);
  });

  testWidgets('switching servers clears the filled password', (tester) async {
    await store.save(saved.withoutAutoLogin());
    await showLogin(tester);
    await tap(tester, '正在访问：${saved.endpoint.url}');
    await tap(tester, kPresetEndpoints.first.label);
    expect(field(tester, 1), isEmpty);
    expect(client.requests, isEmpty);
  });

  testWidgets('cookie login neither displays nor writes password options', (
    tester,
  ) async {
    await showLogin(tester);
    await tap(tester, 'Cookie 登录');
    expect(options(tester), isEmpty);
    await tester.enterText(find.byType(TextField), 'test-cookie');
    await tap(tester, '登录');
    await tap(tester, '确认');
    expect(client.cookie, 'test-cookie');
    expect(session.isLoggedIn, isTrue);
    expect(await store.read(), isNull);
  });

  testWidgets('unreadable records allow manual login without exposing data', (
    tester,
  ) async {
    await store.save(saved);
    final storage = await const FlutterSecureStorage().readAll();
    FlutterSecureStorage.setMockInitialValues({
      storage.keys.single: 'sensitive',
    });
    await showLogin(tester);
    expect(client.requests, isEmpty);
    expect(find.textContaining('sensitive'), findsNothing);
    expect(options(tester), [false, false]);
    expect(
      tester.widget<TextField>(find.byType(TextField).first).enabled,
      isTrue,
    );
  });
}
