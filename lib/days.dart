/// A day as the engine writes it, "2026-12-11", for a calendar to put into words. Days are kept and compared as the engine's
/// text: a [DateTime] of the phone's own is midnight where the phone is then, and another day once it's elsewhere.
DateTime dateOf(String day) => DateTime.parse('${day}T00:00Z');
