import 'package:flutter/material.dart';

import '../../domain/ticket.dart';

/// One glyph per channel family, so an agent can tell an email thread from a
/// Messenger chat without reading a word.
IconData channelIcon(ChannelFamily family) {
  switch (family) {
    case ChannelFamily.email:
      return Icons.mail_outline_rounded;
    case ChannelFamily.chat:
      return Icons.chat_bubble_outline_rounded;
    case ChannelFamily.sms:
      return Icons.sms_outlined;
    case ChannelFamily.phone:
      return Icons.phone_outlined;
    case ChannelFamily.social:
      return Icons.forum_outlined;
    case ChannelFamily.unknown:
      return Icons.alternate_email_rounded;
  }
}
