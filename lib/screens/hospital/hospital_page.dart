import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../hospital/fetching.dart' show kindsAsked;
import '../../hospital/from_hospital.dart';
import '../../hospital/their_hospitals.dart' show AtHospital;
import '../../hospital/updating.dart';
import '../../opening.dart' show Profile;
import '../../when.dart';
import '../frame.dart' show RecordPage;
import '../page.dart';
import '../question.dart';
import 'sent_page.dart';
import 'words.dart';

/// One of a person's hospitals: when its records last came, what it gives, and the way to let go of it.
class HospitalPage extends StatelessWidget {
  const HospitalPage(
    this.its, {
    super.key,
    required this.profile,
    required this.now,
    this.updates = updatesRecords,
    required this.refused,
    required this.update,
    required this.signIn,
    required this.disconnect,
  });
  final AtHospital its;
  final Profile profile;
  final DateTime now;

  /// Whether the records are fetched again later. Without that there's only the first time, which may still be to come.
  final bool updates;

  /// What it didn't give the last time, by lib/hospital's names for the kinds.
  final List<String> refused;
  final VoidCallback update, signIn, disconnect;

  Future<void> _ask(BuildContext context, String name, {required bool hasCome}) async {
    final sure = await Question.ask(
      context,
      title: 'Disconnect from $name?',
      about: [
        if (hasCome) "The records that came from it stay in ${profile.name}'s records.",
        'Sanguity forgets its access to the hospital. To connect again, sign in again.',
        'The hospital may still list Sanguity among your connected apps. You can take it off there.',
      ],
      does: 'Disconnect',
      loses: true,
    );
    if (sure) disconnect();
  }

  @override
  Widget build(BuildContext context) {
    final (:connection, :failed, :isUpdating) = its;
    final name = nameOf(connection.hospital), last = connection.lastGood, until = connection.until;
    final small = Theme.of(context).textTheme.bodySmall, fetches = updates || last == null;
    final ended = fetches && connection.signInNeeded;
    return RecordPage(
      profile: profile,
      title: name,
      hasNotes: false,
      child: PageBody(
        children: [
          Heading(name),
          Group(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: 4,
              children: [
                Heading(switch (last) {
                  null => 'No records yet',
                  final last when updates => 'Last updated ${agoSaid(context, last, now)}',
                  final last =>
                    'Records from ${dayShort(context, last, now)}, ${TimeOfDay.fromDateTime(last).format(context)}',
                }, small: true),
                Text("In ${profile.name}'s records", style: small),
                if (!updates && last != null) const Text(onlyOnceSaid),
                // (an hour's access is nothing to plan by)
                if (until != null && until.difference(now) > const Duration(days: 1))
                  Text('Until ${When.onDay(until).said(context)}', style: small),
                if (ended)
                  Text("Sanguity's access has ended.${last == null ? '' : " ${profile.name}'s records stay."}"),
                if (fetches && failed && !ended && !isUpdating) const Text("The last try didn't work."),
              ],
            ),
          ),
          if (fetches)
            ended
                ? FilledButton(onPressed: signIn, child: const Text(signInAgainButtonSaid))
                : FilledButton(
                    onPressed: isUpdating ? null : update,
                    child: Text(
                      isUpdating
                          ? 'Updating…'
                          : last == null
                          ? 'Get the records'
                          : 'Update',
                    ),
                  ),
          Group(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: 8,
              children: [
                const Heading('What Sanguity asks it for', small: true),
                Text('${capital(kindsAsked.join(', '))}.'),
                if (refused.isNotEmpty) Text(refusedSaid('It', refused)),
                Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: TextButton(
                    style: TextButton.styleFrom(padding: EdgeInsets.zero),
                    onPressed: () => unawaited(
                      RecordPage.push(
                        context,
                        profile: profile,
                        page: (profile) => SentPage(connection, profile: profile, now: now),
                      ),
                    ),
                    child: const Text(whatWasSentSaid),
                  ),
                ),
              ],
            ),
          ),
          OutlinedButton(
            onPressed: () => unawaited(_ask(context, name, hasCome: last != null)),
            child: const Text('Disconnect'),
          ),
        ],
      ),
    );
  }
}
