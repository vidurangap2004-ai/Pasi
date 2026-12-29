import 'dart:async';
import 'dart:math' as math;

import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:geolocator/geolocator.dart';
import 'package:latlong2/latlong.dart';
import 'package:material_ui/material_ui.dart';
import 'package:share_plus/share_plus.dart';

import '../core/app_state.dart';
import '../core/l10n.dart';
import '../core/integrations.dart';
import '../core/transport_live.dart';
import 'integrations_screen.dart' show IntegrationsScreen;

// Dark premium map chrome (Google-Maps-like floating UI) over free,
// keyless OpenStreetMap-based tiles. Lime is the single accent.
const _lime = Color(0xFFBFFF3C);
const _chrome = Color(0xF2151A1F); // near-opaque dark surface
const _chromeSolid = Color(0xFF151A1F);
const _chromeBorder = Color(0x24FFFFFF);
const _muted = Color(0xFF9AA7B4);
const _amber = Color(0xFFFFB84D);

const _maxMarkers = 40; // performance cap; nearest first
const _minZoom = 4.0;
const _maxZoom = 19.0;

/// One free OSM-based tile style. No API key for any of these; the
/// attribution string is always shown on the map.
class _TileStyle {
  const _TileStyle({
    required this.id,
    required this.labelSi,
    required this.labelEn,
    required this.labelJa,
    required this.urlTemplate,
    required this.attribution,
    this.subdomains = const ['a', 'b', 'c'],
    this.maxNativeZoom = 19,
    this.isDark = false,
  });
  final String id;
  final String labelSi;
  final String labelEn;
  final String labelJa;
  final String urlTemplate;
  final String attribution;
  final List<String> subdomains;
  final int maxNativeZoom;
  final bool isDark;

  String label(L10n l) => l.tr(labelSi, labelEn, labelJa);

  /// Tokyo preview tile (z13) for the layer picker.
  String get previewUrl => urlTemplate
      // Satellite style has no subdomains; .first crashed the picker.
      .replaceAll('{s}', subdomains.isEmpty ? 'a' : subdomains.first)
      .replaceAll('{z}', '13')
      .replaceAll('{x}', '7274')
      .replaceAll('{y}', '3225')
      .replaceAll('{r}', '');
}

List<_TileStyle> _tileStyles(String customUrl) => [
  if (customUrl.contains('{z}'))
    _TileStyle(
      id: 'custom',
      labelSi: 'අභිරුචි',
      labelEn: 'Custom',
      labelJa: 'カスタム',
      urlTemplate: customUrl,
      attribution: '© OpenStreetMap contributors · custom tiles',
    ),
  const _TileStyle(
    id: 'satellite',
    labelSi: 'Satellite',
    labelEn: 'Satellite',
    labelJa: 'Satellite',
    // Esri World Imagery: real satellite photography, keyless.
    urlTemplate: 'https://server.arcgisonline.com/ArcGIS/rest/services/World_Imagery/MapServer/tile/{z}/{y}/{x}',
    attribution: 'Esri, Maxar, Earthstar Geographics',
    subdomains: [],
    maxNativeZoom: 18,
    isDark: true,
  ),
  const _TileStyle(
    id: 'osm',
    labelSi: 'සම්මත',
    labelEn: 'Standard',
    labelJa: '標準',
    urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
    attribution: '© OpenStreetMap contributors',
  ),
  const _TileStyle(
    id: 'hot',
    labelSi: 'මානුෂීය',
    labelEn: 'Humanitarian',
    labelJa: '人道支援',
    urlTemplate: 'https://tile-{s}.openstreetmap.fr/hot/{z}/{x}/{y}.png',
    attribution: '© OpenStreetMap contributors · HOT / OSM France',
    maxNativeZoom: 20,
  ),
  const _TileStyle(
    id: 'carto_light',
    labelSi: 'ලා පැහැ',
    labelEn: 'Light',
    labelJa: 'ライト',
    urlTemplate: 'https://{s}.basemaps.cartocdn.com/light_all/{z}/{x}/{y}.png',
    attribution: '© OpenStreetMap contributors © CARTO',
    subdomains: ['a', 'b', 'c', 'd'],
    maxNativeZoom: 20,
  ),
  const _TileStyle(
    id: 'carto_dark',
    labelSi: 'අඳුරු',
    labelEn: 'Dark',
    labelJa: 'ダーク',
    urlTemplate: 'https://{s}.basemaps.cartocdn.com/dark_all/{z}/{x}/{y}.png',
    attribution: '© OpenStreetMap contributors © CARTO',
    subdomains: ['a', 'b', 'c', 'd'],
    maxNativeZoom: 20,
    isDark: true,
  ),
];

enum _Busy { none, locating, searching, nearby }

enum _PlacesSource { none, nearby, search }

/// Full-screen-feel map + live location + nearby stations/bus stops.
/// Tiles: free OpenStreetMap-based styles (© OpenStreetMap contributors,
/// attribution always visible). Search is Nominatim on submit only (no
/// autocomplete, per its usage policy); nearby is Overpass, user-triggered.
/// Location is requested just-in-time, after a rationale sheet, and is
/// never uploaded anywhere except the nearby query the user triggers.
/// No live data is fabricated: distances are straight-line, and line /
/// operator details are only shown when a data source actually provides
/// them (OSM nearby results do not — see the Live ODPT tab for trains).
class TransportMap extends ConsumerStatefulWidget {
  const TransportMap({super.key});
  @override
  ConsumerState<TransportMap> createState() => _MapState();
}

class _MapState extends ConsumerState<TransportMap>
    with AutomaticKeepAliveClientMixin, SingleTickerProviderStateMixin {
  final _mapController = MapController();
  final _search = TextEditingController();
  final _searchFocus = FocusNode();
  StreamSubscription<Position>? _positionSub;
  int _followGeneration = 0;
  late final AnimationController _anim;

  LatLng _center = const LatLng(35.6895, 139.6917); // Tokyo default
  LatLng? _myLocation;
  double? _accuracyMeters;
  bool _follow = false;
  _Busy _busy = _Busy.none;
  String? _message;
  String? _messageAction; // 'appSettings' | 'locationSettings'
  List<StationPlace> _places = const [];
  int _totalPlaces = 0;
  _PlacesSource _source = _PlacesSource.none;
  bool _showResults = false;
  StationPlace? _selected;
  StationPlace? _droppedPin;
  String? _styleId;
  bool _hasQuery = false;
  bool _askedPermission = false;
  bool _searchThisArea = false;
  LatLng? _lastNearbyCenter;
  int _rotationDeg = 0;
  DateTime _lastQueryAt = DateTime.fromMillisecondsSinceEpoch(0);
  DateTime _lastSelectAt = DateTime.fromMillisecondsSinceEpoch(0);
  DateTime _lastTileErrorAt = DateTime.fromMillisecondsSinceEpoch(0);

  // Camera animation tweens (smooth Google-Maps-like pan/zoom).
  Animation<LatLng>? _animPos;
  Animation<double>? _animZoom;
  Animation<double>? _animRot;
  CurvedAnimation? _curve;

  @override
  bool get wantKeepAlive => true;

  @override
  void initState() {
    super.initState();
    _anim = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 650),
    )..addListener(_onAnimTick);
  }

  void _onAnimTick() {
    final pos = _animPos?.value;
    final zoom = _animZoom?.value;
    if (pos == null || zoom == null) return;
    _mapController.move(pos, zoom);
    final rot = _animRot?.value;
    if (rot != null) _mapController.rotate(rot);
  }

  void _animateTo(LatLng target, double zoom, {double? rotation}) {
    final camera = _mapController.camera;
    _anim.stop();
    _curve?.dispose();
    final curve = _curve = CurvedAnimation(
      parent: _anim,
      curve: Curves.easeInOutCubic,
    );
    _animPos = LatLngTween(begin: camera.center, end: target).animate(curve);
    _animZoom = Tween<double>(
      begin: camera.zoom,
      end: zoom.clamp(_minZoom, _maxZoom),
    ).animate(curve);
    _animRot = rotation == null
        ? null
        : Tween<double>(begin: camera.rotation, end: rotation).animate(curve);
    _anim
      ..reset()
      ..forward();
  }

  @override
  void dispose() {
    _positionSub?.cancel();
    _curve?.dispose();
    _anim.dispose();
    _mapController.dispose();
    _search.dispose();
    _searchFocus.dispose();
    super.dispose();
  }

  bool get _isBusy => _busy != _Busy.none;

  /// Nominatim/Overpass courtesy throttle: at most ~1 query/second,
  /// and never two at once. Returns false when the tap should be ignored.
  bool _throttleQuery() {
    if (_isBusy) return false;
    final now = DateTime.now();
    if (now.difference(_lastQueryAt) < const Duration(milliseconds: 1100)) {
      return false;
    }
    _lastQueryAt = now;
    return true;
  }

  void _showMessage(String message, {String? action}) {
    if (!mounted) return;
    setState(() {
      _message = message;
      _messageAction = action;
    });
  }

  // ---------- Location ----------

  /// Follow mode: stream positions and keep the map centred until the
  /// user pans the map or turns Follow off.
  Future<void> _setFollow(bool follow) async {
    // Generation guard: toggling off (or on again) while _locate() is
    // in flight must win over the stale async continuation, otherwise
    // follow silently re-enables and leaks a second subscription.
    final generation = ++_followGeneration;
    if (!follow) {
      await _positionSub?.cancel();
      if (generation == _followGeneration) _positionSub = null;
      if (mounted) setState(() => _follow = false);
      return;
    }
    if (!await _locate() || !mounted || generation != _followGeneration) {
      return;
    }
    setState(() => _follow = true);
    await _positionSub?.cancel();
    if (!mounted || generation != _followGeneration) return;
    _positionSub =
        Geolocator.getPositionStream(
          locationSettings: const LocationSettings(
            accuracy: LocationAccuracy.high,
            distanceFilter: 10,
          ),
        ).listen((pos) {
          if (!mounted || !_follow) return;
          final here = LatLng(pos.latitude, pos.longitude);
          setState(() {
            _myLocation = here;
            _accuracyMeters = pos.accuracy;
            _center = here;
          });
          _mapController.move(here, _mapController.camera.zoom);
        }, onError: (Object e) => _showMessage('Location error: $e'));
  }

  /// Just-in-time permission: explain first (once), then ask. Denial is
  /// graceful — manual search / panning keep working, with a shortcut to
  /// system settings when permission is permanently denied.
  Future<bool> _locate() async {
    if (_isBusy) return _myLocation != null;
    setState(() {
      _busy = _Busy.locating;
      _message = null;
      _messageAction = null;
    });
    try {
      if (!await Geolocator.isLocationServiceEnabled()) {
        _showMessage(
          'Location service is off. Turn it on in Settings, or search for a place.',
          action: 'locationSettings',
        );
        return false;
      }
      var permission = await Geolocator.checkPermission();
      if (permission == LocationPermission.denied && !_askedPermission) {
        final proceed = await _showPermissionRationale();
        if (!mounted) return false;
        if (proceed != true) return false;
      }
      if (permission == LocationPermission.denied) {
        _askedPermission = true;
        permission = await Geolocator.requestPermission();
      }
      if (permission == LocationPermission.deniedForever) {
        _showMessage(
          'Location permission is permanently denied. Turn it on in '
          'Settings, or search manually.',
          action: 'appSettings',
        );
        return false;
      }
      if (permission == LocationPermission.denied) {
        _showMessage(
          'Location permission denied. Move the map manually or search '
          'for a place.',
        );
        return false;
      }
      final pos = await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(
          accuracy: LocationAccuracy.high,
        ),
      );
      final here = LatLng(pos.latitude, pos.longitude);
      if (mounted) {
        setState(() {
          _myLocation = here;
          _accuracyMeters = pos.accuracy;
          _center = here;
        });
        final zoom = math.max(_mapController.camera.zoom, 15.5);
        _animateTo(here, zoom);
      }
      return true;
    } catch (e) {
      _showMessage('Location error: $e');
      return false;
    } finally {
      if (mounted) setState(() => _busy = _Busy.none);
    }
  }

  Future<bool?> _showPermissionRationale() {
    final l = L10n('en'); // Transport labels in English (user request).
    return showModalBottomSheet<bool>(
      context: context,
      backgroundColor: _chromeSolid,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (context) => Padding(
        padding: const EdgeInsets.fromLTRB(24, 16, 24, 28),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const _SheetHandle(),
            const Icon(Icons.my_location, color: _lime, size: 32),
            const SizedBox(height: 12),
            Text(
              l.tr('ඔබේ ස්ථානය', 'Your location', '現在地'),
              style: const TextStyle(
                color: Colors.white,
                fontSize: 19,
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 8),
            const Text(
              'Location is requested only when you tap the button. Your '
              'location is never uploaded; nearby search sends coordinates '
              'to Overpass (OpenStreetMap) only when you tap it.',
              style: TextStyle(color: _muted, height: 1.45),
            ),
            const SizedBox(height: 20),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton(
                    onPressed: () => Navigator.pop(context, false),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: Colors.white,
                      side: const BorderSide(color: _chromeBorder),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(24),
                      ),
                      padding: const EdgeInsets.symmetric(vertical: 14),
                    ),
                    child: Text(l.tr('එපා', 'Not now', '今はしない')),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: FilledButton(
                    onPressed: () => Navigator.pop(context, true),
                    style: FilledButton.styleFrom(
                      backgroundColor: _lime,
                      foregroundColor: Colors.black,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(24),
                      ),
                      padding: const EdgeInsets.symmetric(vertical: 14),
                    ),
                    child: Text(
                      l.tr('ඉදිරියට', 'Continue', '続ける'),
                      style: const TextStyle(fontWeight: FontWeight.w700),
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  // ---------- Nearby / search ----------

  /// Nearby stations & bus stops around [at] (default: map centre, i.e.
  /// what you are looking at — same as "Search this area").
  Future<void> _nearby({LatLng? at}) async {
    if (!_throttleQuery()) return;
    final target = at ?? _center;
    setState(() {
      _busy = _Busy.nearby;
      _message = null;
      _messageAction = null;
    });
    try {
      final places = await NearbyService.nearby(
        target.latitude,
        target.longitude,
      );
      if (!mounted) return;
      setState(() {
        _totalPlaces = places.length;
        _places = places.take(_maxMarkers).toList();
        _source = _PlacesSource.nearby;
        _showResults = false;
        _selected = null;
        _lastNearbyCenter = target;
        _searchThisArea = false;
        if (places.isEmpty) {
          _message = 'No nearby stations found (1.2 km radius).';
        }
      });
    } on IntegrationException catch (e) {
      _showMessage(e.message);
    } catch (e) {
      _showMessage('$e');
    } finally {
      if (mounted) setState(() => _busy = _Busy.none);
    }
  }

  /// Nominatim search on explicit submit only (no autocomplete).
  Future<void> _searchPlace() async {
    final q = _search.text.trim();
    if (q.isEmpty || !_throttleQuery()) return;
    _searchFocus.unfocus();
    setState(() {
      _busy = _Busy.searching;
      _message = null;
      _messageAction = null;
    });
    try {
      final results = await NearbyService.searchPlace(q);
      if (!mounted) return;
      if (results.isEmpty) {
        _showMessage('No results: $q');
        return;
      }
      final first = results.first;
      setState(() {
        _totalPlaces = results.length;
        _places = results.take(_maxMarkers).toList();
        _source = _PlacesSource.search;
        _showResults = results.length > 1;
        _selected = results.length == 1 ? first : null;
        _searchThisArea = false;
      });
      _animateTo(LatLng(first.lat, first.lon), 14);
    } on IntegrationException catch (e) {
      _showMessage(e.message);
    } catch (e) {
      _showMessage('$e');
    } finally {
      if (mounted) setState(() => _busy = _Busy.none);
    }
  }

  void _select(StationPlace place, {bool move = true}) {
    _lastSelectAt = DateTime.now();
    setState(() {
      _selected = place;
      _showResults = false;
    });
    if (move) {
      final zoom = math.max(_mapController.camera.zoom, 15.0);
      _animateTo(LatLng(place.lat, place.lon), zoom);
    }
  }

  bool _isSelected(StationPlace p) =>
      _selected != null &&
      _selected!.lat == p.lat &&
      _selected!.lon == p.lon &&
      _selected!.name == p.name;

  void _clearPlaces() {
    setState(() {
      _places = const [];
      _totalPlaces = 0;
      _source = _PlacesSource.none;
      _showResults = false;
      _selected = null;
      _searchThisArea = false;
      _lastNearbyCenter = null;
    });
  }

  /// Directions intent without a maps SDK / API key: hand the place to
  /// the system share sheet as an OSM directions link + geo: URI, so the
  /// user can open it in whichever maps app they prefer. We never claim
  /// an in-app route we cannot compute.
  Future<void> _shareDirections(StationPlace place) async {
    final lat = place.lat.toStringAsFixed(6);
    final lon = place.lon.toStringAsFixed(6);
    try {
      await SharePlus.instance.share(
        ShareParams(
          text:
              '${place.name}\n'
              'Directions: https://www.openstreetmap.org/directions?to=$lat,$lon\n'
              'geo:$lat,$lon?q=$lat,$lon(${Uri.encodeComponent(place.name)})',
        ),
      );
    } catch (e) {
      _showMessage('$e');
    }
  }

  // ---------- Formatting helpers ----------

  IconData _kindIcon(String kind) => switch (kind) {
    'bus_stop' => Icons.directions_bus,
    'tram_stop' => Icons.tram,
    'pin' => Icons.place,
    'place' => Icons.place_outlined,
    _ => Icons.train,
  };

  String _kindLabel(L10n l, String kind) => switch (kind) {
    'bus_stop' => l.tr('බස් නැවතුම', 'Bus stop', 'バス停'),
    'tram_stop' => l.tr('ට්‍රෑම් නැවතුම', 'Tram stop', '路面電車停留所'),
    'pin' => l.tr('තැබූ පින් එක', 'Dropped pin', 'ドロップピン'),
    'place' => l.tr('ස්ථානය', 'Place', '場所'),
    _ => l.tr('දුම්රිය ස්ථානය', 'Station', '駅'),
  };

  String _fmtDistance(double meters) => meters < 1000
      ? '${meters.round()} m'
      : '${(meters / 1000).toStringAsFixed(1)} km';

  /// Honest distance: from you when we know where you are, otherwise the
  /// Overpass distance from the search centre. Always straight-line.
  String? _distanceLabel(L10n l, StationPlace p) {
    if (_myLocation != null) {
      final m = haversineMeters(
        _myLocation!.latitude,
        _myLocation!.longitude,
        p.lat,
        p.lon,
      );
      return '${_fmtDistance(m)} ${l.tr('ඔබේ සිට (සරල රේඛාව)', 'from you (straight-line)', '現在地から（直線）')}';
    }
    if (p.distanceMeters != null) {
      return '${_fmtDistance(p.distanceMeters!)} ${l.tr('සිතියම් මැද සිට', 'from map centre', '地図の中心から')}';
    }
    return null;
  }

  double get _bottomChromeHeight {
    if (_selected != null) return 192;
    if (_places.isNotEmpty && !_showResults) return 154;
    return 0;
  }

  // ---------- Build ----------

  @override
  Widget build(BuildContext context) {
    super.build(context); // keep-alive
    final app = ref.watch(appStateProvider);
    final l = L10n('en'); // Transport labels in English.
    final styles = _tileStyles(app.settings['tile_url'] ?? '');
    final style = styles.firstWhere(
      (s) => s.id == _styleId,
      orElse: () => styles.firstWhere(
        (s) => s.id == (styles.first.id == 'custom' ? 'custom' : 'satellite'),
        orElse: () => styles.first,
      ),
    );
    final bottomChrome = _bottomChromeHeight;
    final fabBottom = bottomChrome + 24;

    return Stack(
      children: [
        // ---- Full-bleed map ----
        Positioned.fill(
          child: FlutterMap(
            mapController: _mapController,
            options: MapOptions(
              initialCenter: _center,
              initialZoom: 13,
              minZoom: _minZoom,
              maxZoom: _maxZoom,
              backgroundColor: style.isDark
                  ? const Color(0xFF0B0E11)
                  : const Color(0xFFE8E4DA),
              interactionOptions: const InteractionOptions(
                flags: InteractiveFlag.all,
              ),
              onTap: (_, _) {
                // Marker taps also reach here; ignore the echo.
                if (DateTime.now().difference(_lastSelectAt) <
                    const Duration(milliseconds: 350)) {
                  return;
                }
                _searchFocus.unfocus();
                if (_selected != null || _showResults) {
                  setState(() {
                    _selected = null;
                    _showResults = false;
                  });
                }
              },
              onLongPress: (_, point) {
                final pin = StationPlace(
                  name: l.tr('තැබූ පින් එක', 'Dropped pin', 'ドロップピン'),
                  lat: point.latitude,
                  lon: point.longitude,
                  kind: 'pin',
                );
                setState(() => _droppedPin = pin);
                _select(pin, move: false);
              },
              onPositionChanged: (position, hasGesture) {
                _center = position.center;
                if (hasGesture) {
                  if (_anim.isAnimating) _anim.stop();
                  if (_follow) _setFollow(false);
                }
                // Compass button only when actually rotated.
                final rot = position.rotation.round();
                if (rot != _rotationDeg) {
                  setState(() => _rotationDeg = rot);
                }
                // "Search this area" once panned away from last query.
                if (_source == _PlacesSource.nearby &&
                    _lastNearbyCenter != null) {
                  final moved = haversineMeters(
                    position.center.latitude,
                    position.center.longitude,
                    _lastNearbyCenter!.latitude,
                    _lastNearbyCenter!.longitude,
                  );
                  final show = moved > 400;
                  if (show != _searchThisArea) {
                    setState(() => _searchThisArea = show);
                  }
                }
              },
            ),
            children: [
              TileLayer(
                key: ValueKey(style.id),
                urlTemplate: style.urlTemplate,
                subdomains: style.subdomains,
                userAgentPackageName: 'com.viduranga.mylifeos',
                maxNativeZoom: style.maxNativeZoom,
                maxZoom: _maxZoom,
                panBuffer: 1,
                keepBuffer: 2,
                errorTileCallback: (_, _, _) {
                  final now = DateTime.now();
                  if (now.difference(_lastTileErrorAt) >
                      const Duration(seconds: 30)) {
                    _lastTileErrorAt = now;
                    _showMessage(
                      l.tr(
                        'Map tiles could not load (you may be offline).',
                        'Map tiles could not load (you may be offline).',
                        '地図タイルを読み込めませんでした（オフラインの可能性）。',
                      ),
                    );
                  }
                },
              ),
              if (_myLocation != null &&
                  _accuracyMeters != null &&
                  _accuracyMeters! > 0)
                CircleLayer(
                  circles: [
                    CircleMarker(
                      point: _myLocation!,
                      radius: _accuracyMeters!.clamp(5, 500),
                      useRadiusInMeter: true,
                      color: _lime.withValues(alpha: 0.14),
                      borderColor: _lime.withValues(alpha: 0.45),
                      borderStrokeWidth: 1,
                    ),
                  ],
                ),
              MarkerLayer(
                markers: [
                  for (final p in _places) _placeMarker(p),
                  if (_droppedPin != null) _placeMarker(_droppedPin!),
                  if (_myLocation != null)
                    Marker(
                      point: _myLocation!,
                      width: 26,
                      height: 26,
                      child: Container(
                        decoration: BoxDecoration(
                          color: _lime,
                          shape: BoxShape.circle,
                          border: Border.all(color: Colors.white, width: 3),
                          boxShadow: const [
                            BoxShadow(color: Color(0x66000000), blurRadius: 6),
                          ],
                        ),
                      ),
                    ),
                ],
              ),
              Scalebar(
                alignment: Alignment.bottomLeft,
                padding: EdgeInsets.only(left: 12, bottom: bottomChrome + 52),
                textStyle: TextStyle(
                  fontSize: 11,
                  color: style.isDark ? Colors.white70 : Colors.black87,
                  shadows: const [
                    Shadow(color: Color(0x88000000), blurRadius: 3),
                  ],
                ),
                lineColor: style.isDark ? Colors.white70 : Colors.black54,
              ),
            ],
          ),
        ),

        // ---- Busy hairline ----
        if (_isBusy)
          const Positioned(
            top: 0,
            left: 0,
            right: 0,
            child: LinearProgressIndicator(
              minHeight: 3,
              color: _lime,
              backgroundColor: Colors.transparent,
            ),
          ),

        // ---- Floating search bar ----
        Positioned(
          top: 12,
          left: 12,
          right: 12,
          child: Container(
            height: 56,
            decoration: BoxDecoration(
              color: _chrome,
              borderRadius: BorderRadius.circular(28),
              border: Border.all(color: _chromeBorder),
              boxShadow: const [
                BoxShadow(
                  color: Color(0x55000000),
                  blurRadius: 16,
                  offset: Offset(0, 6),
                ),
              ],
            ),
            child: Row(
              children: [
                IconButton(
                  icon: const Icon(Icons.search, color: _lime),
                  tooltip: l.tr('සොයන්න', 'Search', '検索'),
                  onPressed: _isBusy ? null : _searchPlace,
                ),
                Expanded(
                  child: TextField(
                    controller: _search,
                    focusNode: _searchFocus,
                    textInputAction: TextInputAction.search,
                    style: const TextStyle(color: Colors.white, fontSize: 16),
                    cursorColor: _lime,
                    decoration: InputDecoration(
                      hintText: l.tr(
                        'Search place / station',
                        'Search place or station',
                        '場所・駅を検索',
                      ),
                      hintStyle: const TextStyle(color: _muted),
                      border: InputBorder.none,
                      isDense: true,
                    ),
                    onChanged: (v) {
                      final has = v.trim().isNotEmpty;
                      if (has != _hasQuery) setState(() => _hasQuery = has);
                    },
                    onSubmitted: (_) => _searchPlace(),
                  ),
                ),
                if (_hasQuery)
                  IconButton(
                    icon: const Icon(Icons.close, color: _muted),
                    tooltip: l.tr('මකන්න', 'Clear', 'クリア'),
                    onPressed: () {
                      _search.clear();
                      setState(() => _hasQuery = false);
                    },
                  ),
                IconButton(
                  icon: const Icon(Icons.info_outline, color: _muted),
                  tooltip: l.tr('තොරතුරු', 'About this map', 'この地図について'),
                  onPressed: () => _showInfoSheet(l),
                ),
              ],
            ),
          ),
        ),

        // ---- Action chips ----
        Positioned(
          top: 78,
          left: 12,
          right: 12,
          child: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                _MapChip(
                  icon: Icons.train,
                  label: l.tr('ආසන්න ස්ථාන', 'Nearby stations', '近くの駅'),
                  selected: _source == _PlacesSource.nearby,
                  onTap: _isBusy ? null : () => _nearby(),
                ),
                const SizedBox(width: 8),
                _MapChip(
                  icon: Icons.navigation,
                  label: l.tr('අනුගමනය', 'Follow', '追跡'),
                  selected: _follow,
                  onTap: _follow
                      ? () => _setFollow(false)
                      : _isBusy
                      ? null
                      : () => _setFollow(true),
                ),
                if (_searchThisArea) ...[
                  const SizedBox(width: 8),
                  _MapChip(
                    icon: Icons.refresh,
                    label: l.tr(
                      'Search this area',
                      'Search this area',
                      'このエリアを検索',
                    ),
                    selected: true,
                    onTap: _isBusy ? null : () => _nearby(),
                  ),
                ],
              ],
            ),
          ),
        ),

        // ---- Search results dropdown ----
        if (_showResults && _places.isNotEmpty)
          Positioned(top: 126, left: 12, right: 70, child: _resultsCard(l)),

        // ---- Right rail: layers / zoom / compass ----
        Positioned(
          top: 126,
          right: 12,
          child: Column(
            children: [
              _railGroup([
                _railButton(
                  Icons.layers_outlined,
                  l.tr('සිතියම් විලාසය', 'Map style', '地図スタイル'),
                  () => _showLayerSheet(l, styles, style),
                ),
              ]),
              const SizedBox(height: 10),
              _railGroup([
                _railButton(Icons.add, 'Zoom in', () => _zoomBy(1)),
                const Divider(height: 1, color: _chromeBorder),
                _railButton(Icons.remove, 'Zoom out', () => _zoomBy(-1)),
              ]),
              if (_rotationDeg != 0) ...[
                const SizedBox(height: 10),
                _railGroup([
                  _railButton(
                    Icons.north,
                    l.tr('උතුරට', 'Reset north', '北に戻す'),
                    () => _animateTo(
                      _mapController.camera.center,
                      _mapController.camera.zoom,
                      rotation: 0,
                    ),
                    iconTurns: -_rotationDeg / 360,
                    color: _lime,
                  ),
                ]),
              ],
            ],
          ),
        ),

        // ---- Attribution (always visible) ----
        Positioned(
          left: 12,
          bottom: fabBottom,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
            decoration: BoxDecoration(
              color: const Color(0xB3141A1F),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Text(
              style.attribution,
              style: const TextStyle(fontSize: 10.5, color: Colors.white70),
            ),
          ),
        ),

        // ---- My-location FAB ----
        Positioned(
          right: 12,
          bottom: fabBottom,
          child: Semantics(
            button: true,
            label: l.tr('මගේ ස්ථානය', 'My location', '現在地'),
            child: Material(
              color: _lime,
              shape: const CircleBorder(),
              elevation: 6,
              shadowColor: const Color(0x66000000),
              child: InkWell(
                customBorder: const CircleBorder(),
                onTap: _isBusy ? null : _locate,
                child: SizedBox(
                  width: 56,
                  height: 56,
                  child: _busy == _Busy.locating
                      ? const Padding(
                          padding: EdgeInsets.all(16),
                          child: CircularProgressIndicator(
                            strokeWidth: 2.5,
                            color: Colors.black,
                          ),
                        )
                      : Icon(
                          _follow ? Icons.gps_fixed : Icons.my_location,
                          color: Colors.black,
                          size: 26,
                        ),
                ),
              ),
            ),
          ),
        ),

        // ---- Message card ----
        if (_message != null)
          Positioned(
            left: 12,
            right: 80,
            bottom: fabBottom + 68,
            child: Container(
              padding: const EdgeInsets.fromLTRB(14, 10, 6, 10),
              decoration: BoxDecoration(
                color: _chrome,
                borderRadius: BorderRadius.circular(24),
                border: Border.all(color: _chromeBorder),
                boxShadow: const [
                  BoxShadow(color: Color(0x55000000), blurRadius: 14),
                ],
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Padding(
                    padding: EdgeInsets.only(top: 1),
                    child: Icon(Icons.info_outline, color: _amber, size: 19),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          _message!,
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 13.5,
                            height: 1.35,
                          ),
                        ),
                        if (_messageAction != null)
                          TextButton(
                            onPressed: () {
                              if (_messageAction == 'appSettings') {
                                Geolocator.openAppSettings();
                              } else {
                                Geolocator.openLocationSettings();
                              }
                            },
                            style: TextButton.styleFrom(
                              foregroundColor: _lime,
                              padding: EdgeInsets.zero,
                              minimumSize: const Size(0, 32),
                              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                            ),
                            child: Text(
                              l.tr('Settings අරින්න', 'Open settings', '設定を開く'),
                            ),
                          ),
                      ],
                    ),
                  ),
                  IconButton(
                    icon: const Icon(Icons.close, color: _muted, size: 19),
                    visualDensity: VisualDensity.compact,
                    onPressed: () => setState(() {
                      _message = null;
                      _messageAction = null;
                    }),
                  ),
                ],
              ),
            ),
          ),

        // ---- Bottom sheet: selected place / places peek ----
        if (_selected != null)
          Positioned(
            left: 12,
            right: 12,
            bottom: 12,
            child: _selectedCard(l, _selected!),
          )
        else if (_places.isNotEmpty && !_showResults)
          Positioned(left: 12, right: 12, bottom: 12, child: _placesPeek(l)),
      ],
    );
  }

  void _zoomBy(double delta) {
    final camera = _mapController.camera;
    _animateTo(camera.center, camera.zoom + delta);
  }

  Marker _placeMarker(StationPlace p) {
    final selected = _isSelected(p);
    final accent = p.kind == 'bus_stop' ? _amber : _lime;
    return Marker(
      point: LatLng(p.lat, p.lon),
      width: 44,
      height: 44,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () => _select(p),
        child: Center(
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 180),
            width: selected ? 40 : 34,
            height: selected ? 40 : 34,
            decoration: BoxDecoration(
              color: selected ? _lime : _chromeSolid,
              borderRadius: BorderRadius.circular(selected ? 14 : 11),
              border: Border.all(
                color: selected ? Colors.white : accent,
                width: selected ? 2 : 1.5,
              ),
              boxShadow: const [
                BoxShadow(
                  color: Color(0x66000000),
                  blurRadius: 7,
                  offset: Offset(0, 3),
                ),
              ],
            ),
            child: Icon(
              _kindIcon(p.kind),
              size: selected ? 22 : 19,
              color: selected ? Colors.black : accent,
            ),
          ),
        ),
      ),
    );
  }

  Widget _railGroup(List<Widget> children) => Container(
    width: 46,
    decoration: BoxDecoration(
      color: _chrome,
      borderRadius: BorderRadius.circular(16),
      border: Border.all(color: _chromeBorder),
      boxShadow: const [
        BoxShadow(
          color: Color(0x44000000),
          blurRadius: 12,
          offset: Offset(0, 4),
        ),
      ],
    ),
    child: Column(mainAxisSize: MainAxisSize.min, children: children),
  );

  Widget _railButton(
    IconData icon,
    String tooltip,
    VoidCallback onTap, {
    double iconTurns = 0,
    Color color = Colors.white,
  }) => IconButton(
    icon: Transform.rotate(
      angle: iconTurns * 2 * math.pi,
      child: Icon(icon, color: color, size: 22),
    ),
    tooltip: tooltip,
    onPressed: onTap,
    visualDensity: VisualDensity.compact,
    constraints: const BoxConstraints(minWidth: 46, minHeight: 46),
  );

  Widget _resultsCard(L10n l) => Container(
    constraints: const BoxConstraints(maxHeight: 300),
    decoration: BoxDecoration(
      color: _chrome,
      borderRadius: BorderRadius.circular(24),
      border: Border.all(color: _chromeBorder),
      boxShadow: const [
        BoxShadow(
          color: Color(0x55000000),
          blurRadius: 16,
          offset: Offset(0, 6),
        ),
      ],
    ),
    child: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 10, 6, 2),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  '${l.tr('ප්‍රතිඵල', 'Results', '検索結果')} · OpenStreetMap',
                  style: const TextStyle(
                    color: _muted,
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              IconButton(
                icon: const Icon(Icons.close, color: _muted, size: 19),
                visualDensity: VisualDensity.compact,
                onPressed: () => setState(() => _showResults = false),
              ),
            ],
          ),
        ),
        Flexible(
          child: ListView.builder(
            shrinkWrap: true,
            padding: const EdgeInsets.only(bottom: 8),
            itemCount: _places.length,
            itemBuilder: (context, i) {
              final p = _places[i];
              final dist = _distanceLabel(l, p);
              return ListTile(
                dense: true,
                leading: Icon(_kindIcon(p.kind), color: _lime, size: 21),
                title: Text(
                  p.name,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(color: Colors.white, fontSize: 14),
                ),
                subtitle: dist == null
                    ? null
                    : Text(dist, style: const TextStyle(color: _muted)),
                onTap: () => _select(p),
              );
            },
          ),
        ),
      ],
    ),
  );

  Widget _placesPeek(L10n l) {
    final title = _source == _PlacesSource.nearby
        ? l.tr('ආසන්න ස්ථාන', 'Nearby stations & stops', '近くの駅・バス停')
        : l.tr('සෙවුම් ප්‍රතිඵල', 'Search results', '検索結果');
    return Container(
      decoration: BoxDecoration(
        color: _chrome,
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: _chromeBorder),
        boxShadow: const [
          BoxShadow(
            color: Color(0x55000000),
            blurRadius: 16,
            offset: Offset(0, 6),
          ),
        ],
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 4, 0),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    '$title · $_totalPlaces'
                    '${_totalPlaces > _places.length ? ' (${l.tr('ආසන්නතම', 'nearest', '近い順')} ${_places.length})' : ''}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 14.5,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                TextButton(
                  onPressed: () => _showAllPlaces(l),
                  style: TextButton.styleFrom(foregroundColor: _lime),
                  child: Text(l.tr('සියල්ල', 'See all', 'すべて')),
                ),
                IconButton(
                  icon: const Icon(Icons.close, color: _muted, size: 20),
                  visualDensity: VisualDensity.compact,
                  tooltip: l.tr('වසන්න', 'Close', '閉じる'),
                  onPressed: _clearPlaces,
                ),
              ],
            ),
          ),
          SizedBox(
            height: 104,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.fromLTRB(12, 2, 12, 12),
              itemCount: _places.length,
              separatorBuilder: (_, _) => const SizedBox(width: 10),
              itemBuilder: (context, i) {
                final p = _places[i];
                final dist = _distanceLabel(l, p);
                return InkWell(
                  borderRadius: BorderRadius.circular(18),
                  onTap: () => _select(p),
                  child: Container(
                    width: 196,
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: const Color(0xFF1E252D),
                      borderRadius: BorderRadius.circular(18),
                      border: Border.all(color: _chromeBorder),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Icon(
                              _kindIcon(p.kind),
                              color: p.kind == 'bus_stop' ? _amber : _lime,
                              size: 18,
                            ),
                            const SizedBox(width: 6),
                            Expanded(
                              child: Text(
                                _kindLabel(l, p.kind),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  color: _muted,
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 5),
                        Text(
                          p.name,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 14,
                            fontWeight: FontWeight.w600,
                            height: 1.25,
                          ),
                        ),
                        if (dist != null)
                          Padding(
                            padding: const EdgeInsets.only(top: 3),
                            child: Text(
                              dist,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                color: _muted,
                                fontSize: 11.5,
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  Widget _selectedCard(L10n l, StationPlace p) {
    final dist = _distanceLabel(l, p);
    final isTransit = p.kind == 'station' || p.kind == 'tram_stop';
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 14, 8, 14),
      decoration: BoxDecoration(
        color: _chrome,
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: _chromeBorder),
        boxShadow: const [
          BoxShadow(
            color: Color(0x55000000),
            blurRadius: 16,
            offset: Offset(0, 6),
          ),
        ],
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 42,
                height: 42,
                decoration: BoxDecoration(
                  color: _lime.withValues(alpha: 0.16),
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Icon(
                  _kindIcon(p.kind),
                  color: p.kind == 'bus_stop' ? _amber : _lime,
                  size: 23,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      p.name,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 16.5,
                        fontWeight: FontWeight.w700,
                        height: 1.25,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      [
                        _kindLabel(l, p.kind),
                        ?dist,
                        if (dist == null || p.kind == 'pin')
                          '${p.lat.toStringAsFixed(5)}, ${p.lon.toStringAsFixed(5)}',
                      ].join(' · '),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(color: _muted, fontSize: 12.5),
                    ),
                  ],
                ),
              ),
              IconButton(
                icon: const Icon(Icons.close, color: _muted, size: 20),
                visualDensity: VisualDensity.compact,
                tooltip: l.tr('වසන්න', 'Close', '閉じる'),
                onPressed: () => setState(() {
                  if (p.kind == 'pin') _droppedPin = null;
                  _selected = null;
                }),
              ),
            ],
          ),
          if (isTransit)
            Padding(
              padding: const EdgeInsets.only(top: 8, right: 8),
              child: Text(
                l.tr(
                  'No route info in OSM result — see the Live trains tab.',
                  'Line/operator not in the OSM result — see the Live (ODPT) tab.',
                  '路線情報はOSM結果に含まれません。Live（ODPT）タブをご覧ください。',
                ),
                style: const TextStyle(
                  color: _muted,
                  fontSize: 11.5,
                  height: 1.35,
                ),
              ),
            ),
          const SizedBox(height: 12),
          Padding(
            padding: const EdgeInsets.only(right: 8),
            child: Row(
              children: [
                Expanded(
                  child: FilledButton.icon(
                    icon: const Icon(Icons.directions, size: 19),
                    label: Flexible(
                      child: Text(
                        l.tr('මාර්ගය', 'Directions', '経路'),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontWeight: FontWeight.w700),
                      ),
                    ),
                    style: FilledButton.styleFrom(
                      backgroundColor: _lime,
                      foregroundColor: Colors.black,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(24),
                      ),
                      padding: const EdgeInsets.symmetric(vertical: 13),
                    ),
                    onPressed: () => _shareDirections(p),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: OutlinedButton.icon(
                    icon: const Icon(Icons.train, size: 19),
                    label: Flexible(
                      child: Text(
                        l.tr('මෙතැන ආසන්න', 'Nearby here', 'この近くの駅'),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: Colors.white,
                      side: const BorderSide(color: _chromeBorder),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(24),
                      ),
                      padding: const EdgeInsets.symmetric(vertical: 13),
                    ),
                    onPressed: _isBusy
                        ? null
                        : () => _nearby(at: LatLng(p.lat, p.lon)),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  // ---------- Sheets ----------

  Future<void> _showAllPlaces(L10n l) async {
    final picked = await showModalBottomSheet<StationPlace>(
      context: context,
      isScrollControlled: true,
      backgroundColor: _chromeSolid,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (context) => SizedBox(
        height: MediaQuery.of(context).size.height * 0.72,
        child: Column(
          children: [
            const Padding(
              padding: EdgeInsets.only(top: 12),
              child: _SheetHandle(),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 4, 20, 8),
              child: Align(
                alignment: Alignment.centerLeft,
                child: Text(
                  '${l.tr('ස්ථාන', 'Places', '場所')} · ${_places.length}'
                  '${_totalPlaces > _places.length ? ' / $_totalPlaces' : ''} · OpenStreetMap',
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ),
            Expanded(
              child: ListView.builder(
                itemCount: _places.length,
                itemBuilder: (context, i) {
                  final p = _places[i];
                  final dist = _distanceLabel(l, p);
                  return ListTile(
                    leading: Icon(
                      _kindIcon(p.kind),
                      color: p.kind == 'bus_stop' ? _amber : _lime,
                    ),
                    title: Text(
                      p.name,
                      style: const TextStyle(color: Colors.white),
                    ),
                    subtitle: Text(
                      [_kindLabel(l, p.kind), ?dist].join(' · '),
                      style: const TextStyle(color: _muted),
                    ),
                    onTap: () => Navigator.pop(context, p),
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
    if (picked != null && mounted) _select(picked);
  }

  Future<void> _showLayerSheet(
    L10n l,
    List<_TileStyle> styles,
    _TileStyle current,
  ) async {
    final picked = await showModalBottomSheet<_TileStyle>(
      context: context,
      isScrollControlled: true,
      backgroundColor: _chromeSolid,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (context) => SingleChildScrollView(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 28),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const _SheetHandle(),
              Text(
                l.tr('සිතියම් විලාසය', 'Map style', '地図スタイル'),
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 17,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                l.tr(
                  'All free, no API key. OpenStreetMap data.',
                  'All free, no API key. OpenStreetMap data.',
                  'すべて無料、APIキー不要。OpenStreetMapデータ。',
                ),
                style: const TextStyle(color: _muted, fontSize: 12.5),
              ),
              const SizedBox(height: 16),
              GridView.count(
                crossAxisCount: 2,
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                mainAxisSpacing: 12,
                crossAxisSpacing: 12,
                childAspectRatio: 1.45,
                children: [
                  for (final s in styles)
                    InkWell(
                      borderRadius: BorderRadius.circular(18),
                      onTap: () => Navigator.pop(context, s),
                      child: Container(
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(18),
                          border: Border.all(
                            color: s.id == current.id ? _lime : _chromeBorder,
                            width: s.id == current.id ? 2.5 : 1,
                          ),
                        ),
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(16),
                          child: Stack(
                            fit: StackFit.expand,
                            children: [
                              Image.network(
                                s.previewUrl,
                                fit: BoxFit.cover,
                                headers: const {
                                  'User-Agent':
                                      'MyLifeOS/0.1 (com.viduranga.mylifeos)',
                                },
                                errorBuilder: (_, _, _) => Container(
                                  color: s.isDark
                                      ? const Color(0xFF1A2129)
                                      : const Color(0xFFE8E4DA),
                                  child: Icon(
                                    Icons.map_outlined,
                                    color: s.isDark ? _muted : Colors.black45,
                                  ),
                                ),
                              ),
                              Positioned(
                                left: 0,
                                right: 0,
                                bottom: 0,
                                child: Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 10,
                                    vertical: 6,
                                  ),
                                  color: const Color(0xCC151A1F),
                                  child: Row(
                                    children: [
                                      Expanded(
                                        child: Text(
                                          s.label(l),
                                          style: const TextStyle(
                                            color: Colors.white,
                                            fontSize: 13,
                                            fontWeight: FontWeight.w600,
                                          ),
                                        ),
                                      ),
                                      if (s.id == current.id)
                                        const Icon(
                                          Icons.check_circle,
                                          color: _lime,
                                          size: 18,
                                        ),
                                    ],
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 14),
              Text(
                current.attribution,
                style: const TextStyle(color: _muted, fontSize: 11.5),
              ),
            ],
          ),
        ),
      ),
    );
    if (picked != null && mounted) {
      setState(() => _styleId = picked.id);
    }
  }

  void _showInfoSheet(L10n l) {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: _chromeSolid,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (context) => SingleChildScrollView(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(24, 12, 24, 28),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const _SheetHandle(),
              Text(
                l.tr('මෙම සිතියම ගැන', 'About this map', 'この地図について'),
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 17,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 12),
              const Text(
                '• Satellite: Esri World Imagery — Esri, Maxar, '
                'Earthstar Geographics.\n'
                '• Other layers: OpenStreetMap (free, no API key) — '
                '© OpenStreetMap contributors.\n'
                '• Search: Nominatim, only when you tap Search.\n'
                '• Nearby stations: Overpass, only when you tap the button.\n'
                '• Location is requested only on tap; never uploaded.\n'
                '• Distances are straight-line; live trains are in the '
                'Live trains tab.\n'
                '• Long-press to drop a pin.',
                style: TextStyle(color: _muted, height: 1.55, fontSize: 13.5),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _SheetHandle extends StatelessWidget {
  const _SheetHandle();
  @override
  Widget build(BuildContext context) => Center(
    child: Container(
      width: 40,
      height: 4,
      margin: const EdgeInsets.only(bottom: 14),
      decoration: BoxDecoration(
        color: const Color(0xFF3A444F),
        borderRadius: BorderRadius.circular(2),
      ),
    ),
  );
}

class _MapChip extends StatelessWidget {
  const _MapChip({
    required this.icon,
    required this.label,
    required this.selected,
    required this.onTap,
  });
  final IconData icon;
  final String label;
  final bool selected;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: selected ? _lime : _chrome,
      borderRadius: BorderRadius.circular(24),
      elevation: 4,
      shadowColor: const Color(0x44000000),
      child: InkWell(
        borderRadius: BorderRadius.circular(24),
        onTap: onTap,
        child: Container(
          height: 40,
          padding: const EdgeInsets.symmetric(horizontal: 14),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(24),
            border: Border.all(color: selected ? _lime : _chromeBorder),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 18, color: selected ? Colors.black : _lime),
              const SizedBox(width: 7),
              Text(
                label,
                style: TextStyle(
                  color: selected ? Colors.black : Colors.white,
                  fontSize: 13.5,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Live train status + trains (ODPT). Keyless = Toei coverage; with the
/// user's free ODPT key, more operators. Bus positions (GTFS-Realtime)
/// decoding is documented as a next step; bus stops show on the map.
class OdptLiveTab extends ConsumerStatefulWidget {
  const OdptLiveTab({super.key});
  @override
  ConsumerState<OdptLiveTab> createState() => _LiveState();
}

class _LiveState extends ConsumerState<OdptLiveTab> {
  List<TrainInfo> _info = const [];
  List<LiveTrain> _trains = const [];
  String? _error;
  String? _trainsError;
  String? _fetchedAt;
  bool _loading = false;
  bool _hasKey = false;
  String _operatorFilter = 'All';

  @override
  void initState() {
    super.initState();
    // Auto-load live trains when the tab opens — no tap needed.
    WidgetsBinding.instance.addPostFrameCallback((_) => _fetch());
  }

  Future<void> _fetch() async {
    // Called from a post-frame callback: the tab may already be gone.
    if (_loading || !mounted) return;
    setState(() {
      _loading = true;
      _error = null;
      _trainsError = null;
    });
    try {
      final key = await SecureKeys.get('transport_api_key');
      final challengeKey = await SecureKeys.get('odpt_challenge_key');
      _hasKey = key != null && key.isNotEmpty;
      // Fetch status + trains in parallel.
      final results = await Future.wait<Object?>([
        OdptLiveService.trainInfo(
          key,
          challengeKey: challengeKey,
        ).then<Object?>((v) => v).catchError((Object e) => e),
        OdptLiveService.trains(key)
            .then<Object?>((v) => v)
            .catchError((Object e) => e),
      ]);
      if (!mounted) return;
      final infoResult = results[0];
      final trainsResult = results[1];
      setState(() {
        if (infoResult is List<TrainInfo>) {
          _info = infoResult;
        } else {
          _error = infoResult is IntegrationException
              ? infoResult.message
              : 'Could not load train status. Check your connection.';
        }
        if (trainsResult is List<LiveTrain>) {
          _trains = trainsResult;
        } else {
          _trainsError = trainsResult is IntegrationException
              ? trainsResult.message
              : 'Could not load live trains.';
        }
        _fetchedAt = DateTime.now().toString().substring(0, 19);
      });
    } catch (e) {
      if (mounted) {
        setState(() => _error = 'Could not load live trains. Tap Retry.');
      }
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    // Transport labels in English (user request).
    final theme = Theme.of(context);
    final filteredInfo = _info
        .where((t) => _operatorFilter == 'All' || t.operator == _operatorFilter)
        .toList();
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 96),
      children: [
        Text('Live trains (ODPT)', style: theme.textTheme.titleLarge),
        const SizedBox(height: 4),
        Text(
          _hasKey
              ? 'Using your ODPT key — more operators included.'
              : 'Free keyless data: Toei lines only. Add a free ODPT key '
                    'in Settings → Integrations for Tokyo Metro, JR East '
                    'and more.',
        ),
        const SizedBox(height: 12),
        Row(
          children: [
            FilledButton.icon(
              icon: const Icon(Icons.refresh),
              label: Text(_loading ? 'Loading…' : 'Refresh'),
              onPressed: _loading ? null : _fetch,
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                _fetchedAt == null
                    ? 'Not loaded yet'
                    : 'Last updated: $_fetchedAt',
                style: theme.textTheme.bodySmall,
              ),
            ),
          ],
        ),
        if (_loading) ...[
          const SizedBox(height: 12),
          const LinearProgressIndicator(),
          const SizedBox(height: 8),
          const Text('Loading live trains…'),
        ],
        if (_error != null) ...[
          const SizedBox(height: 12),
          Card(
            color: theme.colorScheme.errorContainer,
            child: ListTile(
              leading: const Icon(Icons.error_outline),
              title: const Text('Train status unavailable'),
              subtitle: Text(_error!),
              trailing: TextButton(
                onPressed: _loading ? null : _fetch,
                child: const Text('Retry'),
              ),
            ),
          ),
        ],
        if (!_hasKey) ...[
          const SizedBox(height: 12),
          Card(
            color: theme.colorScheme.secondaryContainer,
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'Want Tokyo Metro, JR East and all operators? Register '
                    'free at developer.odpt.org, then paste your consumer '
                    'key in Settings → Integrations. Approval takes about '
                    '2 working days.',
                  ),
                  const SizedBox(height: 8),
                  FilledButton(
                    onPressed: () => Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (_) => const IntegrationsScreen(),
                      ),
                    ),
                    child: const Text('Add ODPT key'),
                  ),
                ],
              ),
            ),
          ),
        ],
        if (_info.isNotEmpty) ...[
          const SizedBox(height: 16),
          Text('Line status', style: theme.textTheme.titleMedium),
          const SizedBox(height: 8),
          Wrap(
            spacing: 6,
            children: [
              for (final op in {
                'All',
                ..._info.map((t) => t.operator).where((o) => o.isNotEmpty),
              })
                ChoiceChip(
                  label: Text(op),
                  selected: _operatorFilter == op,
                  onSelected: (_) => setState(() => _operatorFilter = op),
                ),
            ],
          ),
          const SizedBox(height: 8),
          for (final info in filteredInfo)
            Card(
              child: ListTile(
                leading: const Icon(Icons.train),
                title: Text('${info.operator} ${info.railway}'),
                subtitle: Text('${info.textJa}\nUpdated: ${info.date}'),
              ),
            ),
        ],
        const SizedBox(height: 16),
        Text(
          'Trains running now (${_trains.length})',
          style: theme.textTheme.titleMedium,
        ),
        const SizedBox(height: 8),
        if (_trainsError != null && _trains.isEmpty)
          Card(
            child: ListTile(
              leading: const Icon(Icons.train_outlined),
              title: const Text('Live train list unavailable'),
              subtitle: Text(_trainsError!),
              trailing: TextButton(
                onPressed: _loading ? null : _fetch,
                child: const Text('Retry'),
              ),
            ),
          )
        else if (!_loading && _trains.isEmpty && _fetchedAt != null)
          const Card(
            child: ListTile(
              leading: Icon(Icons.train_outlined),
              title: Text('No trains reported right now'),
              subtitle: Text(
                'The operator returned an empty list. Tap Refresh to try again.',
              ),
            ),
          )
        else
          for (final t in _trains.take(40))
            ListTile(
              dense: true,
              leading: const Icon(Icons.directions_railway),
              title: Text(
                '${t.railway}: ${t.fromStation}'
                '${t.toStation.isEmpty ? '' : ' → ${t.toStation}'}',
              ),
              subtitle: Text(
                t.delaySeconds > 0
                    ? 'Delay: ${(t.delaySeconds / 60).ceil()} min · ${t.date}'
                    : 'On time · ${t.date}',
              ),
            ),
        const SizedBox(height: 12),
        const Text(
          'Buses: stops are shown on the Map tab. Live Toei Bus positions '
          '(GTFS-Realtime) are a next step — positions are never faked.',
          style: TextStyle(fontSize: 12),
        ),
      ],
    );
  }
}
