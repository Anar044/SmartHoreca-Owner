import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:smart_horeca_owner/core/owner_state.dart';
import 'package:smart_horeca_owner/core/owner_backend.dart';
import 'package:smart_horeca_owner/core/owner_theme.dart';
import 'package:smart_horeca_owner/screens/home_screen.dart';

const _targetDenied = OwnerApiException(
  'IIKO_BROKER_TARGET_DENIED',
  'Сохранённый адрес сервера учёта не разрешён в общем подключении.',
  502,
);

class _HomeReader extends OwnerState {
  final calls = <String>[];
  bool interruptComparison = true;
  OwnerApiException? primaryError;

  @override
  void setLanguage(String value) {
    language = value;
    notifyListeners();
  }

  @override
  Future<Map<String, dynamic>> readDashboardPart(
    String workspace, Set<String> ids, Map<String, String> query, {
    required bool phased, required String section, required bool freshHistory,
  }) async {
    final from = query['from']!;
    final current = from.startsWith('2026');
    calls.add('$section/${current ? 'current' : 'previous'}');
    final error = primaryError;
    if (current && error != null) throw error;
    if (!current && interruptComparison) {
      throw const OwnerApiException('NETWORK_UNAVAILABLE', 'Связь прервана.', 503);
    }
    return {
      'success': true, 'mode': 'calendar', 'section': section,
      'from': from, 'to': query['to'],
      'updatedAt': '2026-11-25T08:00:00Z',
      'scope': {'departmentScopeApplied': true, 'selectedDepartmentIds': ids.toList()},
      'daily': <Map<String, dynamic>>[],
      'metrics': section == 'core'
          ? {'revenue': 100, 'checks': 20}
          : {'discounts': 3, 'surcharges': 1},
    };
  }
}

void main() {
  test('Home tries previous core before adjustments and retries comparison alone', () async {
    final owner = _HomeReader()
      ..live = true
      ..stage = OwnerStage.shell
      ..workspaceId = 'chain'
      ..restaurantIdsByName = {'Центр': 'one'}
      ..selectedRestaurants = {'Центр'}
      ..period = 'Период'
      ..customFrom = DateTime(2026, 1, 1)
      ..customTo = DateTime(2026, 3, 31);
    addTearDown(owner.dispose);
    await owner.loadSummary();
    expect(owner.calls, [
      'core/current', 'core/current', 'core/previous',
      'adjustments/current', 'adjustments/current',
    ]);
    expect(owner.summary?['metrics']['revenue'], 200);
    expect(owner.summary?['metrics']['discounts'], 6);
    expect(owner.dashboardComparisonFailed, isTrue);
    expect(owner.dashboardComparisonError, 'Не удалось загрузить предыдущий период.');
    expect(owner.dashboardComparison, isNull);

    owner.interruptComparison = false;
    owner.calls.clear();
    await owner.retryDashboardComparison();
    expect(owner.calls, [
      'core/previous', 'core/previous', 'adjustments/previous', 'adjustments/previous',
    ]);
    expect(owner.summary?['metrics']['revenue'], 200);
    expect(owner.dashboardComparison?['metrics']['revenue'], 200);
    expect(owner.dashboardComparison?['metrics']['discounts'], 6);
    expect(owner.dashboardComparisonFailed, isFalse);
  });

  test('push covers all accessible restaurants independently of Dashboard', () {
    final state=OwnerState()
      ..availableRestaurants=['RMS 1','RMS 2']
      ..restaurantIdsByName={'RMS 1':'dept-1','RMS 2':'dept-2'}
      ..selectedRestaurants={'RMS 1'};
    addTearDown(state.dispose);
    expect(state.selectedRestaurantIds,{'dept-1'});
    expect(state.pushRestaurantIds,{'dept-1','dept-2'});
  });

  test('Home uses the web accounting-day mode for Today and every period', () {
    expect(OwnerState.dashboardDateMode, 'calendar');
  });

  test('other screens use their own fallback for branded backend errors', () {
    const fallback = 'Не удалось загрузить кассы.';
    expect(ownerErrorMessage(_targetDenied, fallback), fallback);
    expect(ownerErrorMessage(const OwnerApiException(
        'UPSTREAM_ERROR', 'Ошибка соединения с iikoOffice.', 502), fallback),
      fallback);
    expect(ownerErrorMessage(const OwnerApiException(
        'NETWORK_UNAVAILABLE', 'Связь прервана.', 503), fallback),
      'Связь прервана.');
  });

  test('Home compares with the immediately preceding equal-length period', () {
    final state = OwnerState();
    addTearDown(state.dispose);
    final now = DateTime(2026, 11, 25);
    expect(OwnerState.previousReportDates(state.reportDates(now: now)), {
      'from': '2026-11-24', 'to': '2026-11-24',
    });
    state.period = 'Месяц';
    expect(OwnerState.previousReportDates(state.reportDates(now: now)), {
      'from': '2026-09-27', 'to': '2026-10-26',
    });
    expect(OwnerState.previousReportDates({
      'from': '2024-02-28', 'to': '2024-03-01',
    }), {
      'from': '2024-02-25', 'to': '2024-02-27',
    });
  });

  test('financial summary cache is bound to tenant, department and period', () {
    final state = OwnerState();
    addTearDown(state.dispose);
    final exact = OwnerState.summaryCacheKey('ws-1', ['r2','r1'],
      '2026-11-04','2026-11-04','calendar');
    expect(exact, OwnerState.summaryCacheKey('ws-1', ['r1','r2'],
      '2026-11-04','2026-11-04','calendar'));
    state.rememberResponse(exact, {'metrics': {'revenue': 123}});
    expect(state.cachedResponse(exact)?['metrics']['revenue'],123);
    for (final different in [
      OwnerState.summaryCacheKey('ws-2',['r1','r2'],
        '2026-11-04','2026-11-04','calendar'),
      OwnerState.summaryCacheKey('ws-1',['r1'],
        '2026-11-04','2026-11-04','calendar'),
      OwnerState.summaryCacheKey('ws-1',['r1','r2'],
        '2026-11-03','2026-11-03','calendar'),
    ]) {
      expect(state.cachedResponse(different), isNull);
    }
    state.clearResponseCache();
    expect(state.cachedResponse(exact),isNull);
  });

  testWidgets('Home localizes a rejected connection and can retry it', (tester) async {
    await tester.binding.setSurfaceSize(const Size(375, 812));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final owner = _HomeReader()
      ..live = true
      ..stage = OwnerStage.shell
      ..workspaceId = 'chain'
      ..availableRestaurants = ['Центр']
      ..restaurantIdsByName = {'Центр': 'one'}
      ..selectedRestaurants = {'Центр'}
      ..period = 'Период'
      ..customFrom = DateTime(2026, 12, 3)
      ..customTo = DateTime(2026, 12, 3)
      ..primaryError = _targetDenied;
    addTearDown(owner.dispose);
    await owner.loadSummary();
    await tester.pumpWidget(OwnerScope(state: owner,
      child: MaterialApp(theme: OwnerPalette.light, darkTheme: OwnerPalette.dark,
        home: const Scaffold(body: OwnerHomeScreen()))));
    expect(find.text('Не удалось загрузить сводку.'), findsOneWidget);
    expect(find.textContaining(_targetDenied.code), findsNothing);
    expect(find.textContaining(_targetDenied.message), findsNothing);
    expect(find.textContaining('HTTP 502'), findsNothing);

    owner.setLanguage('English');
    await tester.pump();
    expect(find.text('Could not load the summary.'), findsOneWidget);
    owner.setLanguage('Azərbaycan');
    await tester.pump();
    expect(find.text('Xülasəni yükləmək mümkün olmadı.'), findsOneWidget);
    owner.setLanguage('Русский');

    final dispatcher = tester.binding.platformDispatcher;
    addTearDown(dispatcher.clearPlatformBrightnessTestValue);
    addTearDown(dispatcher.clearTextScaleFactorTestValue);
    dispatcher.platformBrightnessTestValue = Brightness.dark;
    dispatcher.textScaleFactorTestValue = 2;
    await tester.binding.setSurfaceSize(const Size(812, 375));
    await tester.pumpAndSettle();
    expect(find.text('Не удалось загрузить сводку.'), findsOneWidget);
    expect(tester.takeException(), isNull);

    owner.primaryError = null;
    await tester.ensureVisible(find.text('Повторить'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Повторить'));
    await tester.pumpAndSettle();
    expect(find.text('Не удалось загрузить сводку.'), findsNothing);
    expect(owner.summary, isNotNull);
  });

  testWidgets('Home retains verified figures and warns on failed refresh',
      (tester) async {
    final owner = OwnerState()
      ..live = true
      ..availableRestaurants = ['RMS 1']
      ..selectedRestaurants = {'RMS 1'}
      ..restaurantIdsByName = {'RMS 1': 'rms1'}
      ..dashboardError = '${_targetDenied.message} (${_targetDenied.code} · HTTP 502)'
      ..summary = {
        'success': true,
        'updatedAt': '2026-11-04T08:32:00Z',
        'metrics': {
          'revenue': 120.0, 'checks': 3,
          'avgCheck': 40.0, 'grossProfit': 50.0,
          'discounts': 2.0, 'surcharges': 0.0, 'costOfGoods': 70.0
        },
        'daily': <Map<String, dynamic>>[]
      };
    addTearDown(owner.dispose);
    await tester.pumpWidget(OwnerScope(state:owner,
      child:const MaterialApp(home:Scaffold(body:OwnerHomeScreen()))));
    await tester.pump();
    expect(find.text('Выручка'),findsWidgets);
    expect(find.textContaining('120.00 AZN'),findsWidgets);
    expect(find.textContaining(_targetDenied.code), findsNothing);
    expect(find.textContaining('Не удалось обновить сводку.'), findsOneWidget);
    expect(find.textContaining('Последняя успешная загрузка'),findsOneWidget);
  });
  testWidgets('Home has no outdated open-shift operational-day card',
      (tester) async {
    final owner = OwnerState()
      ..live = true
      ..availableRestaurants = ['RMS 1']
      ..selectedRestaurants = {'RMS 1'}
      ..restaurantIdsByName = {'RMS 1': 'rms1'}
      ..summary = {
        'success': true,
        'mode': 'calendar',
        'metrics': {
          'revenue': 120.0, 'checks': 3,
          'avgCheck': 40.0, 'grossProfit': 50.0,
          'discounts': 2.0, 'surcharges': 0.0, 'costOfGoods': 70.0
        },
        'daily': <Map<String, dynamic>>[]
      };
    addTearDown(owner.dispose);
    await tester.pumpWidget(OwnerScope(
      state: owner,
      child: const MaterialApp(home: Scaffold(body: OwnerHomeScreen())),
    ));
    await tester.pump();
    expect(find.text('Выручка'), findsWidgets);
    expect(find.text('Операционный день по кассовым сменам'), findsNothing);
    expect(find.textContaining('продолжившаяся после полуночи'), findsNothing);
  });

  testWidgets('each live Home KPI shows a scoped previous-period value',
      (tester) async {
    await tester.binding.setSurfaceSize(const Size(375, 812));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final owner = OwnerState()
      ..live = true
      ..workspaceId = 'ws-1'
      ..availableRestaurants = ['Центр']
      ..restaurantIdsByName = {'Центр': 'dept-1'}
      ..selectedRestaurants = {'Центр'}
      ..period = 'Период'
      ..customFrom = DateTime(2026, 11, 7)
      ..customTo = DateTime(2026, 11, 8)
      ..summary = {
        'metrics': {
          'revenue': 120, 'checks': 3, 'avgCheck': 40, 'grossProfit': 50,
          'discounts': 2, 'surcharges': 5, 'costOfGoods': 70,
        },
      };
    addTearDown(owner.dispose);
    owner.rememberResponse(
      OwnerState.summaryCacheKey(
        'ws-1', ['dept-1'], '2026-11-05', '2026-11-06', 'calendar',
      ),
      {
        'metrics': {
          'revenue': 90, 'checks': 2, 'avgCheck': 45, 'grossProfit': 30,
          'discounts': 1, 'surcharges': 0, 'costOfGoods': 60,
        },
      },
    );
    await tester.pumpWidget(OwnerScope(
      state: owner,
      child: const MaterialApp(home: Scaffold(body: OwnerHomeScreen())),
    ));
    expect(find.text('Предыдущий период · 05.11.2026 – 06.11.2026'), findsOneWidget);
    for (final value in [
      '90.00 AZN', '2', '45.00 AZN', '30.00 AZN',
      '1.00 AZN', '0.00 AZN', '60.00 AZN',
    ]) {
      expect(find.text(value), findsOneWidget);
    }
    owner.restaurantIdsByName = {'Центр': 'dept-2'};
    expect(owner.dashboardComparison, isNull);
    expect(tester.takeException(), isNull);
  });
}
