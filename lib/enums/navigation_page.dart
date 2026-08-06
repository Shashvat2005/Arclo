enum NavigationPage {
  home,
  trips,
  settings,
}

extension NavigationPageIndex on NavigationPage {
  int get index {
    switch (this) {
      case NavigationPage.settings:
        return 0;
      case NavigationPage.trips:
        return 1;
      case NavigationPage.home:
        return 2;
    }
  }
}