import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:editor_temas_mobile/main.dart' show Paints;
import 'package:editor_temas_mobile/desktop_store.dart' show map;
import 'package:flutter_test/flutter_test.dart';
import 'package:editor_temas_mobile/widget_preview.dart';

void main(){
  test('original WorldClock modes use 132x120 tiles with 12px gaps',(){
    expect(worldClockSize({'sizeMode':'2x2'}),const Size(276,252));
    expect(worldClockSize({'sizeMode':'4x1','clockCount':4}),const Size(564,120));
    expect(worldClockSize({'sizeMode':'4x1','clockCount':4,'vertical':true}),const Size(132,516));
    expect(worldClockSize({'sizeMode':'4x1','clockCount':1}),const Size(132,120));
  });
  testWidgets('resource and timer previews contain the original three separate labels', (tester) async {
    final theme=map(jsonDecode(File('assets/schemes/bibian.json').readAsStringSync()));
    for(final kind in ['resources','timers']) {
      await tester.pumpWidget(MaterialApp(home:Center(child:SizedBox(width:420,height:120,child:WidgetPreview(kind:kind,entry:{'vertical':false},p:Paints(theme,'dark'),size:const Size(420,120),image:(_)=>const SizedBox(),wallpaper:'',now:DateTime(2026,11,28))))));
      for(final label in kind=='resources'?['CPU','RAM','Disk']:['Focus','Stopwatch','Countdown']) {
        expect(find.text(label),findsOneWidget);
      }
      expect(tester.takeException(),isNull);
    }
  });

  test('calendar has 42 cells, Monday first, adjacent months',(){
    final cells=calendarCells(DateTime(2026,11,27));
    expect(cells.length,42);
    expect(cells.first,DateTime(2026,10,26));
    expect(cells.last,DateTime(2026,12,6));
    expect(cells.where((d)=>d.month==11).length,30);
    expect(calendarCells(DateTime(2024,2,1)).where((d)=>d.month==2).length,29);
  });
  test('QML calendar snap thresholds',(){
    expect(snapCardMode('calendar',const Size(276,252),const Offset(-100,0),'2x2'),'1x1');
    expect(snapCardMode('calendar',const Size(276,252),const Offset(80,0),'2x2'),'2x3');
    expect(snapCardMode('calendar',const Size(276,252),const Offset(0,-50),'2x2'),'1x2');
    expect(snapCardMode('calendar',const Size(132,120),const Offset(100,60),'1x1'),'2x2');
  });
}
