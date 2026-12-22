# issue-160: an accepted phone call ends the show

Owner: ringing must not disturb the show; only an accepted call ends it.

Before: iOS keeps the mic through a ringing banner (stage mode asks for no interruptions from
system alerts). After accepting, the mic was interrupted and the lights went on with demo
frames. Android had no call handling.

Now (`call_exit_enabled`, off): while the show is open the screen asks once a second whether a
call is connected (iOS `CXCallObserver`, Android `AudioManager.mode`, no new permission). A call
that connects during the show leaves it, the same way as the user's exit. Internet calls count.

Limits: a full-screen ringing screen puts the app in the background and the show pauses until
it returns. iOS may not run the check while suspended, so a call that is accepted and ended
entirely outside the app is missed. CallKit is not allowed in the China App Store. Swift and
Kotlin are not compiled here; not tried on a phone.
