import 'package:flutter_test/flutter_test.dart';

import 'package:fittrack/app/fit_track_app.dart';

void main() {
  testWidgets('shows the FitTrack foundation screen', (tester) async {
    await tester.pumpWidget(const FitTrackApp());

    expect(find.text('FitTrack'), findsOneWidget);
    expect(find.text('A stronger routine,\nbuilt around you.'), findsOneWidget);
    expect(find.text('Your foundation is ready'), findsOneWidget);
  });
}
