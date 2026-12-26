/// The app and the tests import DashboardCore only. Its public API uses types of the package that
/// runs gh, such as `LoginCode` and `CommandRunner`, so it passes the package on.
@_exported import GHWrapper
/// Only `Firebase`, which holds the models and the errors. The package also has a `CommandRunner` and a `ProcessRunner`, and those
/// would clash with the ones above.
@_exported import struct FirebaseWrapper.Firebase
/// Only `Tracker`, which holds the models, the protocols and the errors, for the same reason.
@_exported import enum JiraWrapper.Tracker
/// What the features share. The app and the code here get it without an import of its own.
@_exported import Shared
