/// Whether records are fetched from a hospital again once they're here: by "Update", by pulling Today down, and by itself when the
/// app is opened a day later. Only in a build for trying, with made-up patients.
///
/// The engine knows a result by its time and its name, and not by the hospital's number for it: one whose time the
/// hospital put right comes in once more, beside the earlier one, and with a value put right as well, the wrong one stays too. A
/// paper that couldn't be fetched the first time, or that the hospital changed, isn't taken. So for now a person's records
/// come from a hospital once.
const updatesRecords = bool.fromEnvironment('EPIC_PRACTICE');
