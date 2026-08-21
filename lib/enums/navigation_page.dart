/// The tabs in the main navigation shell.
///
/// Compass sits beside Home because it is a driving tool rather than a record
/// of past drives; Trips and Settings keep their existing meaning.
///
/// Declaration order is the shell's page order, and the built-in `index` is
/// what everything reads. An extension used to redefine `index` as
/// settings=0, trips=1, home=2 — the reverse — but an extension member never
/// wins over a real one, so `NavigationPage.home.index` was always 0 and the
/// contradiction stayed dormant. It has been removed rather than corrected:
/// two orderings for one enum is the bug, whichever way round they are.
enum NavigationPage { home, compass, trips, settings }
