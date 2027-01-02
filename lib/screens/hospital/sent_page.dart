import 'package:material_ui/material_ui.dart';

import '../../hospital/connection.dart' show Connection, sentKept;
import '../../hospital/fetching.dart' show sentSaid;
import '../../opening.dart' show Profile;
import '../frame.dart' show RecordPage;
import '../page.dart';
import 'words.dart';

/// What the app sent to one hospital, the latest first.
class SentPage extends StatelessWidget {
  const SentPage(this.connection, {super.key, required this.profile, required this.now});
  final Connection connection;
  final Profile profile;
  final DateTime now;

  @override
  Widget build(BuildContext context) {
    final sent = connection.sent, times = sent.keys.toList()..sort((a, b) => b.compareTo(a));
    final small = Theme.of(context).textTheme.bodySmall;
    return RecordPage(
      profile: profile,
      title: whatWasSentSaid,
      hasNotes: false,
      child: PageBody(
        children: [
          const Heading(whatWasSentSaid),
          Text(
            "Sanguity only asks ${nameOf(connection.hospital)} for ${profile.name}'s records. Nothing from the records on "
            'this phone is sent.',
          ),
          Text('All of it went to ${connection.hospital.server.host}.', style: small),
          if (times.isEmpty)
            const Text('Nothing on the list yet.')
          else ...[
            for (final at in times)
              Group(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  spacing: 4,
                  children: [
                    Heading(
                      '${dayShort(context, at, now)}, ${TimeOfDay.fromDateTime(at).format(context)}',
                      small: true,
                    ),
                    for (final said in sentSaid(sent[at]!)) Text(said),
                  ],
                ),
              ),
            Text('The last $sentKept times are listed, until you disconnect.', style: small),
          ],
        ],
      ),
    );
  }
}
