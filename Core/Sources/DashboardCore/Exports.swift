/// The app and the tests import DashboardCore only. Its public API uses types of the package that
/// runs gh, such as `LoginCode` and `CommandRunner`, so it passes the package on.
@_exported import GHWrapper
