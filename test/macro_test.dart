import 'package:flutter_test/flutter_test.dart';
import 'package:woo_management_app/features/support/data/macro_repository.dart';
import 'package:woo_management_app/features/support/domain/macro.dart';

void main() {
  const ctx = MacroContext(
    firstName: 'Megan',
    fullName: 'Megan Brown',
    agentName: 'Kenny Lee',
    ticketNumber: '32387',
  );

  group('MacroText.fill', () {
    test('fills the usual spellings of the same placeholders', () {
      expect(MacroText.fill('Hi {{first_name}},', ctx), 'Hi Megan,');
      expect(MacroText.fill('Hi {{ customer.firstName }},', ctx), 'Hi Megan,');
      expect(MacroText.fill('Dear {{customer_name}}', ctx), 'Dear Megan Brown');
      expect(MacroText.fill('Dear {{name}}', ctx), 'Dear Megan Brown');
      expect(MacroText.fill('Re: ticket {{ticket.number}}', ctx), 'Re: ticket 32387');
      expect(MacroText.fill('Regards, {{agent_name}}', ctx), 'Regards, Kenny Lee');
      expect(MacroText.fill('Regards, {{agent.first_name}}', ctx), 'Regards, Kenny');
      expect(MacroText.fill('{{operator_name}}', ctx), 'Kenny Lee');
    });

    test('fills Richpanel\'s %First Name% spelling and leaves percentages', () {
      expect(MacroText.fill('Hello %First Name%,', ctx), 'Hello Megan,');
      expect(MacroText.fill('Dear %Customer Name%', ctx), 'Dear Megan Brown');
      const sale = '20% off today, and 20% tomorrow';
      expect(MacroText.fill(sale, ctx), sale);
      expect(MacroText.unresolved(sale, ctx), isEmpty);
      expect(MacroText.unresolved('Use %Coupon Code%', ctx), ['%Coupon Code%']);
    });

    test('leaves a placeholder it cannot place, and reports it', () {
      const body = 'Use code {{coupon_code}} at checkout, {{first_name}}.';
      expect(MacroText.fill(body, ctx), 'Use code {{coupon_code}} at checkout, Megan.');
      expect(MacroText.unresolved(body, ctx), ['{{coupon_code}}']);
    });

    test('falls back to the other name when one is missing', () {
      const only = MacroContext(fullName: 'Megan Brown');
      expect(MacroText.fill('{{first_name}}', only), 'Megan');
      const first = MacroContext(firstName: 'Megan');
      expect(MacroText.fill('{{customer_name}}', first), 'Megan');
    });

    test('text without placeholders passes through untouched', () {
      const body = 'Orders ship within 2 business days.';
      expect(MacroText.fill(body, ctx), body);
    });
  });

  group('Macro', () {
    test('preview is the first line, shortened', () {
      const m = Macro(id: 'a', title: 'T', body: 'First line\nSecond line');
      expect(m.preview, 'First line');
      final long = Macro(id: 'b', title: 'T', body: 'x' * 120);
      expect(long.preview.length, 90);
    });
  });

  group('MemoryMacroRepository', () {
    test('save assigns ids, keeps title order, delete removes', () async {
      final repo = MemoryMacroRepository();
      final b = await repo.save(const Macro(id: '', title: 'Shipping', body: 'b'));
      final a = await repo.save(const Macro(id: '', title: 'Coupons', body: 'a'));
      expect(b.id, isNotEmpty);
      expect(repo.macros.map((m) => m.title), ['Coupons', 'Shipping']);
      await repo.save(a.copyWith(body: 'edited'));
      expect(repo.macros.first.body, 'edited');
      await repo.delete(b.id);
      expect(repo.macros.map((m) => m.title), ['Coupons']);
    });

    test('watch emits the current list first', () async {
      final repo = MemoryMacroRepository(const [
        Macro(id: '1', title: 'One', body: 'x'),
      ]);
      final first = await repo.watch().first;
      expect(first.single.title, 'One');
    });
  });

  group('FirestoreMacroRepository.macroFrom', () {
    test('reads the fields and tolerates missing ones', () {
      final m = FirestoreMacroRepository.macroFrom('id1', {
        'title': 'Disclaimer',
        'body': 'Not medical advice.',
        'updatedBy': 'Megan',
      });
      expect(m.id, 'id1');
      expect(m.title, 'Disclaimer');
      expect(m.updatedBy, 'Megan');
      expect(m.updatedAt, isNull);
      final empty = FirestoreMacroRepository.macroFrom('id2', {});
      expect(empty.title, '');
    });
  });
}
