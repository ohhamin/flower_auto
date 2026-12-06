import 'package:flutter_test/flutter_test.dart';
import 'package:flower_auto/main.dart';
void main() {
  test('원화 표시', () {
    expect(money(80000),'80,000원');
    expect(money(null),'미확인');
  });
  test('상태 및 발신 채널 표시', () {
    expect(status('WAITING'),'주문대기');
    expect(status('PAID'),'매출확정');
    expect(fields['orderer'],'보내는 사람');
    expect(status('CHANGE_REVIEW'),'변경·취소 확인');
    expect(source('KAKAO'),'카카오톡');
  });
}
