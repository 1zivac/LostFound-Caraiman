import 'package:flutter_test/flutter_test.dart';
import 'package:lostfound_caraiman/data/repository.dart';

void main(){
 test('board filters by lost or found type and search',()async{
  final repo=MockLostRepository();
  final found=await repo.board(type:'Нашёл',search:'зонт');
  expect(found.length,1);
  expect(found.first.title,'Зонт в клетку');
 });
 test('claim creates a message thread',()async{
  final repo=MockLostRepository();
  final claim=await repo.createClaim('demo',1,'На кошельке есть небольшая наклейка.');
  final messages=await repo.messages('demo',claim.id);
  expect(messages.length,1);
  expect(messages.first.text,contains('наклейка'));
 });
}
