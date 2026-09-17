import 'package:flutter_test/flutter_test.dart';
import 'package:woo_management_app/core/utils/html_text.dart';

/// Richpanel's "plain" bodies are HTML about half the time, and email replies
/// drag the whole thread along underneath. These pin what the inbox shows.
void main() {
  group('htmlToPlainText', () {
    test('turns paragraphs and breaks into lines, drops the rest', () {
      const html =
          '<p style="margin: 0px;">Hello Harold,</p>'
          '<p style="margin: 0px;"><br></p>'
          '<p style="margin: 0px;">Thanks &amp; regards,</p>';
      expect(htmlToPlainText(html), 'Hello Harold,\n\nThanks & regards,');
    });

    test('leaves genuinely plain text alone, apart from line endings', () {
      const plain =
          'I’ve been reconstructing peptides for years\r\n'
          'Sent from my iPhone';
      expect(
        htmlToPlainText(plain),
        'I’ve been reconstructing peptides for years\nSent from my iPhone',
      );
    });

    test('drops style and head blocks from whole email documents', () {
      const doc =
          '<html><head><meta charset="utf-8"><title>x</title>'
          '<style>.a{color:red}</style></head>'
          '<body><div>Order did not arrive.</div>'
          '<!-- tracking pixel --><div>Was it sent?</div></body></html>';
      expect(htmlToPlainText(doc), 'Order did not arrive.\nWas it sent?');
    });

    test(
      'decodes named and numeric entities, including non-breaking space',
      () {
        expect(
          htmlToPlainText(
            'UPS&nbsp;said &#x2019;delivered&#8217; &lt;3 &copy;',
          ),
          'UPS said ’delivered’ <3 ©',
        );
      },
    );

    test('collapses runs of blank lines to one', () {
      expect(htmlToPlainText('a\n\n\n\n\nb'), 'a\n\nb');
    });

    test('handles emoji and markup mixed into "plain" bodies', () {
      const s =
          'You’ll get replies here and in your email: <br/> ✉️ '
          '<b>h@example.com</b><br> </br> We’ll be back in \n 🕒 <b> 8 Hours</b>';
      expect(
        htmlToPlainText(s),
        'You’ll get replies here and in your email:\n✉️ h@example.com\n'
        'We’ll be back in\n🕒 8 Hours',
      );
    });
  });

  group('previewText', () {
    test('flattens to one line and truncates with an ellipsis', () {
      final long = List.filled(40, 'word').join(' ');
      final out = previewText('<p>first</p><p>$long</p>', maxLength: 30);
      expect(out.contains('\n'), isFalse);
      expect(out.length, lessThanOrEqualTo(31));
      expect(out.endsWith('…'), isTrue);
      expect(out.startsWith('first word'), isTrue);
    });

    test('returns short text untouched', () {
      expect(previewText('  hi  there '), 'hi there');
    });
  });

  group('splitQuotedText', () {
    test('cuts at an "On … wrote:" attribution line', () {
      const text =
          'Still cloudy after a fresh vial.\n\n'
          'On Sep 16, 2026, at 21:26, Profound Aminos Support <s@x.com> wrote:\n'
          '> Thanks for reaching out.';
      final split = splitQuotedText(text);
      expect(split.visible, 'Still cloudy after a fresh vial.');
      expect(split.hasQuoted, isTrue);
      expect(split.quoted, startsWith('On Sep 16'));
    });

    test('cuts at a two-line attribution', () {
      const text =
          'Thanks!\nOn Tue, 16 Sep 2026 at 21:26 Support\n'
          '<s@x.com> wrote:\nold text';
      final split = splitQuotedText(text);
      expect(split.visible, 'Thanks!');
      expect(split.quoted, startsWith('On Tue'));
    });

    test('cuts at the first ">"-prefixed line', () {
      final split = splitQuotedText('new\n> old\n> older');
      expect(split.visible, 'new');
      expect(split.quoted, '> old\n> older');
    });

    test('cuts at an Outlook header block', () {
      const text =
          'Refund please.\n\nFrom: Support\nSent: Monday\nTo: me\n'
          'Subject: Re: order\n\nOriginal body';
      final split = splitQuotedText(text);
      expect(split.visible, 'Refund please.');
      expect(split.quoted, startsWith('From: Support'));
    });

    test('keeps a message intact when nothing is quoted', () {
      final split = splitQuotedText('Just a normal message.\nTwo lines.');
      expect(split.visible, 'Just a normal message.\nTwo lines.');
      expect(split.hasQuoted, isFalse);
    });

    test('never hides a message that is only a quote', () {
      final split = splitQuotedText('> the whole thing is quoted');
      expect(split.visible, '> the whole thing is quoted');
      expect(split.hasQuoted, isFalse);
    });
  });

  group('stripQuotedHtml', () {
    test('removes nested blockquotes and says so', () {
      const html =
          '<div>reply</div><blockquote>a<blockquote>b</blockquote>'
          'c</blockquote><div>sig</div>';
      final out = stripQuotedHtml(html);
      expect(out.html, '<div>reply</div><div>sig</div>');
      expect(out.removed, isTrue);
    });

    test('reports nothing removed when there is no quote', () {
      final out = stripQuotedHtml('<p>hello</p>');
      expect(out.html, '<p>hello</p>');
      expect(out.removed, isFalse);
    });
  });

  test('looksLikeHtml is not fooled by a lone angle bracket', () {
    expect(looksLikeHtml('a < b and c > d'), isFalse);
    expect(looksLikeHtml('<b>x</b>'), isTrue);
    expect(looksLikeHtml('<br/>'), isTrue);
  });
}
