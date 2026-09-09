import '../domain/directory.dart';
import 'richpanel_api_client.dart';

/// Read access to the Richpanel directory: agents, tags and teams.
///
/// Ticket methods deliberately live elsewhere and are not stubbed here — as of
/// the API probe the production key returns 403 on `/tickets`, so writing ticket
/// code now would mean writing it blind against a shape nobody has seen. This
/// class covers exactly what the key can reach today.
abstract class SupportDirectoryRepository {
  /// Agents who can be assigned a ticket.
  Future<List<Agent>> getAgents({bool forceRefresh = false});

  /// Every tag defined on the account.
  Future<List<Tag>> getTags({bool forceRefresh = false});

  /// Teams a ticket can be routed to.
  Future<List<Team>> getTeams({bool forceRefresh = false});

  void clearCache();
}

class _Cached<T> {
  final List<T> items;
  final DateTime at;
  const _Cached(this.items, this.at);
  bool isFresh(Duration ttl) => DateTime.now().difference(at) < ttl;
}

class RichpanelDirectoryRepository implements SupportDirectoryRepository {
  final RichpanelApiClient _api;

  /// Directory data changes rarely — an agent joins, a tag is added — so an hour
  /// is generous without risking a stale assignment dropdown for a whole session.
  static const Duration _ttl = Duration(hours: 1);

  _Cached<Agent>? _agents;
  _Cached<Tag>? _tags;
  _Cached<Team>? _teams;

  RichpanelDirectoryRepository(this._api);

  @override
  Future<List<Agent>> getAgents({bool forceRefresh = false}) async {
    if (!forceRefresh && _agents != null && _agents!.isFresh(_ttl)) {
      return _agents!.items;
    }
    final items = await _fetchList('/users', 'user', Agent.tryParse);
    // Admins first, then alphabetical — the people most likely to be assigned
    // shouldn't be buried under an alphabetised list of 7+ names.
    items.sort((a, b) {
      if (a.isAdmin != b.isAdmin) return a.isAdmin ? -1 : 1;
      return a.name.toLowerCase().compareTo(b.name.toLowerCase());
    });
    _agents = _Cached(items, DateTime.now());
    return items;
  }

  @override
  Future<List<Tag>> getTags({bool forceRefresh = false}) async {
    if (!forceRefresh && _tags != null && _tags!.isFresh(_ttl)) {
      return _tags!.items;
    }
    final items = await _fetchList('/tags', 'tag', Tag.tryParse);
    items.sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
    _tags = _Cached(items, DateTime.now());
    return items;
  }

  @override
  Future<List<Team>> getTeams({bool forceRefresh = false}) async {
    if (!forceRefresh && _teams != null && _teams!.isFresh(_ttl)) {
      return _teams!.items;
    }
    final items = await _fetchList('/teams', 'team', Team.tryParse);
    items.sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
    _teams = _Cached(items, DateTime.now());
    return items;
  }

  /// Richpanel wraps collections in a singular key — `{"user": [...]}`,
  /// `{"tag": [...]}`, `{"team": [...]}` — which is why the key is a parameter
  /// rather than assumed to match the path.
  Future<List<T>> _fetchList<T>(
    String path,
    String envelopeKey,
    T? Function(Map<String, dynamic>) parse,
  ) async {
    final json = await _api.get(path);
    final raw = json[envelopeKey];
    if (raw is! List) {
      throw RichpanelException(
        RichpanelErrorKind.badResponse,
        'GET $path: expected a list under "$envelopeKey", got ${raw.runtimeType}',
      );
    }
    final out = <T>[];
    for (final row in raw) {
      if (row is! Map<String, dynamic>) continue;
      final parsed = parse(row);
      // Skip unusable rows rather than failing the whole list — one bad record
      // shouldn't empty the assignment dropdown.
      if (parsed != null) out.add(parsed);
    }
    return out;
  }

  @override
  void clearCache() {
    _agents = null;
    _tags = null;
    _teams = null;
  }
}
