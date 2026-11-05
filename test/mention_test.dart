import 'package:flutter_test/flutter_test.dart';
import 'package:woo_management_app/core/utils/html_text.dart';
import 'package:woo_management_app/features/support/domain/mention.dart';

void main() {
  const kenny = MentionTarget(
    id: '9de103a8-191b-4785-846b-150d7d1f6db8',
    name: 'Kenny',
    email: 'kenny@profoundaminos.com',
  );
  const megan = MentionTarget(id: 'm1', name: 'Megan B', email: 'megan@x.com');

  group('MentionMarkup.noteHtml', () {
    test('wraps the note and turns tokens into Richpanel mention elements', () {
      final html = MentionMarkup.noteHtml('@Kenny see this', [kenny]);
      expect(html, startsWith('<p><rp-agent-mention data-mention-id="${kenny.id}" '));
      expect(html, contains('data-mention-label="Kenny"'));
      expect(html, contains('data-mention-email="kenny@profoundaminos.com"'));
      expect(html, contains('data-mention-type="user">\u200B<span>@Kenny</span>\u200B</rp-agent-mention>'));
      expect(html, endsWith(' see this</p>'));
    });

    test('escapes the rest, keeps line breaks, matches longer names first', () {
      const megan2 = MentionTarget(id: 'm2', name: 'Megan', email: null);
      final html = MentionMarkup.noteHtml(
        'Hi @Megan B & @Megan\n<careful>',
        [megan2, megan],
      );
      expect(html, contains('data-mention-id="m1"'));
      expect(html, contains('data-mention-id="m2"'));
      expect(html, contains(' &amp; '));
      expect(html, contains('<br>&lt;careful&gt;'));
      expect(html.indexOf('data-mention-id="m1"'), lessThan(html.indexOf('data-mention-id="m2"')));
    });

    test('a mention whose token was deleted is not sent', () {
      final html = MentionMarkup.noteHtml('plain note', [kenny]);
      expect(html, '<p>plain note</p>');
      expect(MentionMarkup.stillMentioned('plain note', kenny), isFalse);
      expect(MentionMarkup.stillMentioned('@Kenny?', kenny), isTrue);
    });
  });

  group('MentionMarkup.parse', () {
    test('reads what the Richpanel web app writes', () {
      const html =
          '<p><rp-agent-mention data-mention-id="fd8b0047" data-mention-label="Mujtaba Abbas" '
          'data-mention-email="m@x.com" data-mention-type="user">\u200B<span>@Mujtaba Abbas</span>'
          '\u200B</rp-agent-mention> see thiis kindly </p>';
      final found = MentionMarkup.parse(html);
      expect(found, [const MentionTarget(id: 'fd8b0047', name: 'Mujtaba Abbas', email: 'm@x.com')]);
    });

    test('round trips through noteHtml', () {
      final html = MentionMarkup.noteHtml('@Kenny and @Megan B please', [kenny, megan]);
      expect(MentionMarkup.parse(html), [kenny, megan]);
    });

    test('the note still reads as words once the markup is stripped', () {
      final html = MentionMarkup.noteHtml('@Kenny see this', [kenny]);
      expect(htmlToPlainText(html).replaceAll('\u200B', ''), '@Kenny see this');
    });
  });
}
