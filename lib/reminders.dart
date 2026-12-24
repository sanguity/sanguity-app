/// The phone's own notifications of doses that are due.
class Reminders {
  const Reminders();

  /// To be called after each change of a schedule. It does nothing yet: the app sets no notifications, and doesn't ask for
  /// the phone's permission to. The choice itself, "Remind me", is kept by the engine.
  void changed() {}
}
