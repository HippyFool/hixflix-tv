// HixFlix TV. Added to Moonfin on 2027-01-02. GPL-3.0, like the rest of this repository.
import 'dart:async';

/// What the HixFlix app on a phone asks this TV to do with sport. It comes from the home server through Jellyfin.
class HixflixRemote {
  HixflixRemote._();

  static final _asks = StreamController<String>.broadcast();

  /// The channel to put on, or an empty string to stop the one that's on.
  static Stream<String> get channels => _asks.stream;

  /// Takes a Jellyfin DisplayContent command if it's one of ours.
  static bool take(Map<String, String> arguments) {
    if (arguments['ItemType'] != 'HixFlixChannel') return false;
    _asks.add(arguments['ItemId'] ?? '');
    return true;
  }

  /// Closes the sport player that's open, if there is one. That player sets this.
  static bool Function()? closeSport;

  /// Changes the open sport player to another channel. False if it can't. That player sets this.
  static bool Function(String id)? changeSport;
}
