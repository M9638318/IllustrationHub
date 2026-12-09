import 'package:bloc_test/bloc_test.dart';
import 'package:comic_reader/presentation/reader/bloc/reader_bloc.dart';
import 'package:comic_reader/presentation/reader/bloc/reader_event.dart';
import 'package:comic_reader/presentation/reader/bloc/reader_state.dart';
import 'package:comic_reader/presentation/reader/widgets/reader_controls.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';

class _MockReaderBloc extends MockBloc<ReaderEvent, ReaderState>
    implements ReaderBloc {}

void main() {
  testWidgets(
    'vertical swipe starting on the bottom progress slider scrolls the reader',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(400, 820));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final bloc = _MockReaderBloc();
      final initialState = const ReaderState(
        status: ReaderStatus.loaded,
        layoutMode: LayoutMode.vertical,
        showControls: true,
        currentPage: 0,
        totalPages: 24,
        chapterTitle: 'Test chapter',
      );
      whenListen(
        bloc,
        const Stream<ReaderState>.empty(),
        initialState: initialState,
      );
      final scrollController = ScrollController();
      addTearDown(scrollController.dispose);

      await tester.pumpWidget(
        MaterialApp(
          home: BlocProvider<ReaderBloc>.value(
            value: bloc,
            child: Scaffold(
              body: Stack(
                fit: StackFit.expand,
                children: [
                  ListView(
                    controller: scrollController,
                    children: const [SizedBox(height: 2600)],
                  ),
                  ReaderControls(
                    verticalScrollController: scrollController,
                  ),
                ],
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(scrollController.offset, 0);
      await tester.drag(find.byType(Slider), const Offset(0, -180));
      await tester.pumpAndSettle();

      expect(scrollController.offset, greaterThan(0));
    },
  );
}
