import 'package:flutter_test/flutter_test.dart';
import 'package:flutter/material.dart';
import 'package:flower_auto/main.dart';
void main() {
  test('모델 목록은 기존 설정을 보존', () {
    expect(modelChoices('custom-old')['custom-old'],isNotNull);
    expect(modelChoices('gpt-5.4-mini').length,apiModels.length);
  });
  testWidgets('입력 팝업 종료 후 컨트롤러 해제', (tester) async {
    bool closed=false;
    await tester.pumpWidget(MaterialApp(home:Builder(builder:(ctx)=>Scaffold(body:TextButton(
      onPressed:() async {
        final c=TextEditingController();
        await inputDialog<bool>(context:ctx,builder:(dialog)=>AlertDialog(
          content:TextField(controller:c),
          actions:[TextButton(onPressed:()=>Navigator.pop(dialog,true),child:const Text('저장'))],
        ));
        c.dispose();closed=true;
      },child:const Text('열기'))))));
    await tester.tap(find.text('열기'));await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField),'test');
    await tester.tap(find.text('저장'));await tester.pumpAndSettle();
    expect(closed,isTrue);
    expect(tester.takeException(),isNull);
  });
  test('원화 표시', () {
    expect(money(80000),'80,000원');
    expect(money(null),'미확인');
  });
  test('상태 및 발신 채널 표시', () {
    expect(status('WAITING'),'주문대기');
    expect(status('PAID'),'매출확정');
    expect(fields['orderer'],'보내는 사람(통계)');
    expect(flowerProducts.length,41);
    expect(flowerProducts.toSet().length,41);
    expect(flowerProducts,contains('근조3단'));
    expect(fields.keys,containsAll(['recipient','mobile','settlementTotal','ribbonSender5']));
    expect(status('CHANGE_REVIEW'),'변경·취소 확인');
    expect(source('KAKAO'),'카카오톡');
  });
}
