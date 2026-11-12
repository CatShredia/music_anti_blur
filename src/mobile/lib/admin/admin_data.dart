// Модели админских списков, корзины, статистики, пользователей и журнала (спринт 12.1).

DateTime? _date(Object? v) => v == null ? null : DateTime.tryParse(v as String);
int _int(Object? v) => (v as num?)?.toInt() ?? 0;

/// Страница админского списка: `{ items, nextCursor }`.
class AdminPageData<T> {
  AdminPageData(this.items, this.nextCursor);

  final List<T> items;
  final String? nextCursor;

  static AdminPageData<T> parse<T>(Object? data, T Function(Map<String, dynamic>) map) {
    final json = data as Map<String, dynamic>;
    return AdminPageData(
      [for (final r in json['items'] as List<dynamic>) map(r as Map<String, dynamic>)],
      json['nextCursor'] as String?,
    );
  }
}

const _keep = Object();

/// Параметры админских списков (F2): поиск, фильтр, сортировка.
class AdminListQuery {
  const AdminListQuery({this.q = '', this.filter, this.sort, this.dir});

  final String q;
  final String? filter;
  final String? sort;
  final String? dir;

  AdminListQuery copyWith({String? q, Object? filter = _keep, Object? sort = _keep, Object? dir = _keep}) => AdminListQuery(
        q: q ?? this.q,
        filter: identical(filter, _keep) ? this.filter : filter as String?,
        sort: identical(sort, _keep) ? this.sort : sort as String?,
        dir: identical(dir, _keep) ? this.dir : dir as String?,
      );

  Map<String, dynamic> toParams() => {
        if (q.trim().isNotEmpty) 'q': q.trim(),
        if (filter != null) 'filter': filter,
        if (sort != null) 'sort': sort,
        if (dir != null) 'dir': dir,
      };
}

class AdminArtistRow {
  AdminArtistRow({required this.id, required this.name, required this.albumCount, required this.trackCount, this.coverUrl, this.updatedAt});

  final String id;
  final String name;
  final String? coverUrl;
  final int albumCount;
  final int trackCount;
  final DateTime? updatedAt;

  factory AdminArtistRow.fromJson(Map<String, dynamic> j) => AdminArtistRow(
        id: j['id'] as String,
        name: j['name'] as String,
        coverUrl: j['coverUrl'] as String?,
        albumCount: _int(j['albumCount']),
        trackCount: _int(j['trackCount']),
        updatedAt: _date(j['updatedAt']),
      );
}

class AdminAlbumRow {
  AdminAlbumRow({
    required this.id,
    required this.title,
    required this.artistId,
    required this.artistName,
    required this.trackCount,
    this.year,
    this.coverUrl,
    this.updatedAt,
  });

  final String id;
  final String title;
  final int? year;
  final String? coverUrl;
  final String artistId;
  final String artistName;
  final int trackCount;
  final DateTime? updatedAt;

  factory AdminAlbumRow.fromJson(Map<String, dynamic> j) {
    final artist = (j['artist'] as Map<String, dynamic>?) ?? const {};
    return AdminAlbumRow(
      id: j['id'] as String,
      title: j['title'] as String,
      year: (j['year'] as num?)?.toInt(),
      coverUrl: j['coverUrl'] as String?,
      artistId: artist['id'] as String? ?? '',
      artistName: artist['name'] as String? ?? '',
      trackCount: _int(j['trackCount']),
      updatedAt: _date(j['updatedAt']),
    );
  }
}

class AdminArtistAlbum {
  AdminArtistAlbum({required this.id, required this.title, this.year, this.coverUrl});

  final String id;
  final String title;
  final int? year;
  final String? coverUrl;

  factory AdminArtistAlbum.fromJson(Map<String, dynamic> j) => AdminArtistAlbum(
        id: j['id'] as String,
        title: j['title'] as String,
        year: (j['year'] as num?)?.toInt(),
        coverUrl: j['coverUrl'] as String?,
      );
}

class AdminArtistDetail {
  AdminArtistDetail({required this.id, required this.name, required this.albums, required this.albumCount, required this.trackCount, this.coverUrl});

  final String id;
  final String name;
  final String? coverUrl;
  final List<AdminArtistAlbum> albums;
  final int albumCount;
  final int trackCount;

  factory AdminArtistDetail.fromJson(Map<String, dynamic> j) => AdminArtistDetail(
        id: j['id'] as String,
        name: j['name'] as String,
        coverUrl: j['coverUrl'] as String?,
        albums: [for (final a in j['albums'] as List<dynamic>? ?? const []) AdminArtistAlbum.fromJson(a as Map<String, dynamic>)],
        albumCount: _int(j['albumCount']),
        trackCount: _int(j['trackCount']),
      );
}

/// Живые дочерние объекты (E1).
class Dependents {
  const Dependents({required this.albumCount, required this.trackCount});

  final int albumCount;
  final int trackCount;

  bool get any => albumCount + trackCount > 0;

  factory Dependents.fromJson(Map<String, dynamic> j) => Dependents(albumCount: _int(j['albumCount']), trackCount: _int(j['trackCount']));
}

class DeletedArtist {
  DeletedArtist({required this.id, required this.name, required this.albumCount, required this.trackCount, required this.deletedAt, required this.purgeAt});

  final String id;
  final String name;
  final int albumCount;
  final int trackCount;
  final DateTime deletedAt;
  final DateTime purgeAt;

  factory DeletedArtist.fromJson(Map<String, dynamic> j) => DeletedArtist(
        id: j['id'] as String,
        name: j['name'] as String,
        albumCount: _int(j['albumCount']),
        trackCount: _int(j['trackCount']),
        deletedAt: DateTime.parse(j['deletedAt'] as String),
        purgeAt: DateTime.parse(j['purgeAt'] as String),
      );
}

/// `GET /admin/stats` (F1).
class AdminStats {
  AdminStats(this.attention, this.totals, this.users);

  final Map<String, int> attention;
  final Map<String, int> totals;
  final Map<String, int> users;

  factory AdminStats.fromJson(Map<String, dynamic> j) {
    Map<String, int> m(Object? v) => {for (final e in ((v as Map<String, dynamic>?) ?? const {}).entries) e.key: _int(e.value)};
    return AdminStats(m(j['attention']), m(j['totals']), m(j['users']));
  }
}

class AdminQuota {
  const AdminQuota({required this.usedBytes, required this.maxBytes, required this.usedFiles, required this.maxFiles});

  final int usedBytes;
  final int maxBytes;
  final int usedFiles;
  final int maxFiles;

  factory AdminQuota.fromJson(Map<String, dynamic> j) =>
      AdminQuota(usedBytes: _int(j['usedBytes']), maxBytes: _int(j['maxBytes']), usedFiles: _int(j['usedFiles']), maxFiles: _int(j['maxFiles']));
}

class AdminUserRow {
  AdminUserRow({
    required this.id,
    required this.role,
    required this.quota,
    required this.quotaOverridden,
    this.login,
    this.email,
    this.lastLoginAt,
    this.avatarUrl,
    this.avatarColor,
  });

  final String id;
  final String? login;
  final String? email;
  final String role;
  final DateTime? lastLoginAt;
  final AdminQuota quota;
  final bool quotaOverridden;
  final String? avatarUrl;
  final String? avatarColor;

  String get label => login ?? email ?? id;

  factory AdminUserRow.fromJson(Map<String, dynamic> j) => AdminUserRow(
        id: j['id'] as String,
        login: j['login'] as String?,
        email: j['email'] as String?,
        role: j['role'] as String? ?? 'user',
        lastLoginAt: _date(j['lastLoginAt']),
        quota: AdminQuota.fromJson((j['quota'] as Map<String, dynamic>?) ?? const {}),
        quotaOverridden: j['quotaOverridden'] as bool? ?? false,
        avatarUrl: j['avatarUrl'] as String?,
        avatarColor: j['avatarColor'] as String?,
      );
}

class AuditEntry {
  AuditEntry({
    required this.id,
    required this.at,
    required this.action,
    required this.entityType,
    this.adminUserId,
    this.adminName,
    this.entityId,
    this.summary,
    this.requestId,
    this.adminAvatarUrl,
    this.adminAvatarColor,
  });

  final String id;
  final DateTime at;
  final String? adminUserId;
  final String? adminName;
  final String action;
  final String entityType;
  final String? entityId;
  final String? summary;
  final String? requestId;
  final String? adminAvatarUrl;
  final String? adminAvatarColor;

  factory AuditEntry.fromJson(Map<String, dynamic> j) => AuditEntry(
        id: '${j['id']}',
        at: DateTime.parse(j['at'] as String),
        adminUserId: j['adminUserId'] as String?,
        adminName: j['adminName'] as String?,
        action: j['action'] as String,
        entityType: j['entityType'] as String? ?? '',
        entityId: j['entityId'] as String?,
        summary: j['summary'] as String?,
        requestId: j['requestId'] as String?,
        adminAvatarUrl: j['adminAvatarUrl'] as String?,
        adminAvatarColor: j['adminAvatarColor'] as String?,
      );
}
