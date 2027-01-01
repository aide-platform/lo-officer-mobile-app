import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:liaison_officer/core/services/pick_services.dart';
import 'package:liaison_officer/features/helpdesk/data/helpdesk_repository.dart';
import 'package:liaison_officer/features/helpdesk/data/helpdesk_updates.dart';
import 'package:liaison_officer/features/helpdesk/domain/helpdesk_models.dart';
import 'package:liaison_officer/features/helpdesk/presentation/helpdesk_auto_refresh.dart';
import 'package:liaison_officer/features/helpdesk/presentation/helpdesk_screen.dart';
import 'package:liaison_officer/features/helpdesk/presentation/query_detail_screen.dart';
import 'package:liaison_officer/features/liaison_officer/data/repository/mock_lo_portal_repository.dart';
import 'package:liaison_officer/features/liaison_officer/presentation/bloc/lo_portal_bloc.dart';

HelpdeskQuery query(String id, {String? title}) => HelpdeskQuery(
  id: id,
  ticketNo: 'T-$id',
  queryTypeName: 'Transport',
  title: title ?? 'Query $id',
  description: '',
  attachments: const [],
  status: HelpdeskStatus.open,
);

HelpdeskComment reply(String body) => HelpdeskComment(
  senderType: 'TEAM',
  senderName: 'Team',
  body: body,
  attachments: const [],
);

class FakeRepository extends HelpdeskRepository {
  FakeRepository() : super(dio: Dio());

  List<HelpdeskQuery> all = [query('1')];
  List<HelpdeskComment> messages = [];
  bool offline = false;
  int listCalls = 0;
  int detailCalls = 0;
  Completer<void>? holdDetail;

  @override
  Future<List<HelpdeskQuery>> fetchQueries({
    int page = 0,
    String? search,
  }) async {
    listCalls++;
    if (offline) throw Exception('offline');
    return all
        .skip(page * HelpdeskRepository.pageSize)
        .take(HelpdeskRepository.pageSize)
        .toList();
  }

  @override
  Future<HelpdeskQueryDetail> fetchQuery(String id) async {
    detailCalls++;
    final answer = HelpdeskQueryDetail(
      query: query(id),
      messages: List.of(messages),
    );
    if (offline) throw Exception('offline');
    await holdDetail?.future;
    return answer;
  }

  @override
  Future<HelpdeskQueryDetail> addComment({
    required String queryId,
    required String text,
    required List<PickedFileBytes> files,
    void Function(double progress)? onProgress,
  }) async {
    messages = [...messages, reply(text)];
    return HelpdeskQueryDetail(query: query(queryId), messages: messages);
  }
}

void main() {
  late FakeRepository repo;
  setUp(() => repo = FakeRepository());

  Future<void> show(WidgetTester tester, Widget screen) async {
    final bloc = LoPortalBloc(repository: MockLoPortalRepository());
    addTearDown(bloc.close);
    await tester.pumpWidget(
      BlocProvider.value(value: bloc, child: MaterialApp(home: screen)),
    );
    await tester.pump();
    await tester.pump();
  }

  Future<void> tick(WidgetTester tester) async {
    await tester.pump(HelpdeskAutoRefresh.interval);
    await tester.pump();
  }

  Future<void> lifecycle(
    WidgetTester tester,
    List<AppLifecycleState> states,
  ) async {
    for (final s in states) {
      tester.binding.handleAppLifecycleStateChanged(s);
    }
    await tester.pump();
    await tester.pump();
  }

  const toBackground = [
    AppLifecycleState.inactive,
    AppLifecycleState.hidden,
    AppLifecycleState.paused,
  ];
  const toForeground = [
    AppLifecycleState.hidden,
    AppLifecycleState.inactive,
    AppLifecycleState.resumed,
  ];

  testWidgets('an open query shows a new reply without a push', (tester) async {
    await show(tester, QueryDetailScreen(query: query('1'), repository: repo));
    repo.messages = [reply('Car is booked')];
    await tick(tester);
    expect(find.text('Car is booked'), findsOneWidget);
  });

  testWidgets('no requests in the background, one refresh on return', (
    tester,
  ) async {
    await show(tester, QueryDetailScreen(query: query('1'), repository: repo));
    await lifecycle(tester, toBackground);
    await tester.pump(HelpdeskAutoRefresh.interval * 5);
    expect(repo.detailCalls, 1);
    repo.messages = [reply('Answered')];
    await lifecycle(tester, toForeground);
    expect(repo.detailCalls, 2);
    expect(find.text('Answered'), findsOneWidget);
  });

  testWidgets('a refresh keeps the comment being typed', (tester) async {
    await show(tester, QueryDetailScreen(query: query('1'), repository: repo));
    await tester.enterText(find.byType(TextField), 'My draft');
    repo.messages = [reply('Hello')];
    await tick(tester);
    expect(find.text('Hello'), findsOneWidget);
    expect(find.text('My draft'), findsOneWidget);
  });

  testWidgets('a slow refresh does not hide a comment just sent', (
    tester,
  ) async {
    await show(tester, QueryDetailScreen(query: query('1'), repository: repo));
    repo.holdDetail = Completer<void>();
    await tick(tester);
    await tester.enterText(find.byType(TextField), 'Sent comment');
    await tester.ensureVisible(find.text('Submit'));
    await tester.tap(find.text('Submit'));
    await tester.pump();
    await tester.pump();
    repo.holdDetail!.complete();
    await tester.pump();
    await tester.pump();
    expect(find.text('Sent comment'), findsOneWidget);
    await tester.pump(const Duration(seconds: 5));
  });

  testWidgets('a push refreshes only the query it is about', (tester) async {
    await show(tester, QueryDetailScreen(query: query('1'), repository: repo));
    HelpdeskUpdates.instance.notify('2');
    await tester.pump();
    expect(repo.detailCalls, 1);
    HelpdeskUpdates.instance.notify('1');
    await tester.pump();
    expect(repo.detailCalls, 2);
  });

  testWidgets('the list updates and survives a failed refresh', (tester) async {
    await show(tester, HelpdeskScreen(repository: repo));
    repo.all = [query('1', title: 'New title')];
    await tick(tester);
    expect(find.text('New title'), findsOneWidget);
    repo.offline = true;
    await tick(tester);
    expect(find.text('New title'), findsOneWidget);
    expect(find.text('Could not load queries'), findsNothing);
  });

  testWidgets('a refresh keeps older pages that are already loaded', (
    tester,
  ) async {
    repo.all = [for (var i = 1; i <= 15; i++) query('$i')];
    await show(tester, HelpdeskScreen(repository: repo));
    await tester.scrollUntilVisible(find.text('Query 15'), 300);
    await tester.pump();
    await tick(tester);
    expect(find.text('Query 15'), findsOneWidget);
  });

  testWidgets('the covered list does not poll and refreshes on return', (
    tester,
  ) async {
    await show(tester, HelpdeskScreen(repository: repo));
    final nav = tester.state<NavigatorState>(find.byType(Navigator).first);
    unawaited(
      nav.push(MaterialPageRoute<void>(builder: (_) => const Placeholder())),
    );
    await tester.pump(const Duration(seconds: 1));
    await tick(tester);
    expect(repo.listCalls, 1);
    nav.pop();
    await tester.pump(const Duration(seconds: 1));
    await tick(tester);
    expect(repo.listCalls, 2);
  });
}
