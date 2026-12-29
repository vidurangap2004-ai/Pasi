import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:geolocator/geolocator.dart';
import 'package:latlong2/latlong.dart';
import 'package:material_ui/material_ui.dart';

import '../core/app_state.dart';
import '../core/integrations.dart';
import '../core/transport_live.dart';
import 'integrations_screen.dart' show IntegrationsScreen;

/// Map + live location + nearby stations/bus stops.
/// Tiles: OpenStreetMap (© OpenStreetMap contributors, shown on map).
/// Location is requested just-in-time and never uploaded anywhere except
/// the nearby/weather queries the user explicitly triggers.
class TransportMap extends ConsumerStatefulWidget {
  const TransportMap({super.key});
  @override
  ConsumerState<TransportMap> createState() => _MapState();
}

class _MapState extends ConsumerState<TransportMap> {
  final _mapController = MapController();
  final _search = TextEditingController();
  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  LatLng _center = const LatLng(35.6895, 139.6917); // Tokyo default
  LatLng? _myLocation;
  bool _follow = false;
  bool _busy = false;
  String? _message;
  List<StationPlace> _places = const [];

  Future<void> _locate() async {
    setState(() {
      _busy = true;
      _message = null;
    });
    try {
      if (!await Geolocator.isLocationServiceEnabled()) {
        throw IntegrationException(
          'Location service අක්‍රියයි. Settings වලින් සක්‍රිය කරන්න, නැතිනම් ස්ථානය සොයන්න.',
        );
      }
      var permission = await Geolocator.checkPermission();
      if (permission == LocationPermission.denied) {
        // Just-in-time request with explanation shown in UI text.
        permission = await Geolocator.requestPermission();
      }
      if (permission == LocationPermission.denied ||
          permission == LocationPermission.deniedForever) {
        throw IntegrationException(
          'Location අවසරය ලැබුණේ නැත. සිතියම අතින් ගෙන යන්න හෝ ස්ථානය සොයන්න. '
          '(Manual search still works.)',
        );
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
          _center = here;
        });
        _mapController.move(here, 15);
      }
    } on IntegrationException catch (e) {
      if (mounted) setState(() => _message = e.message);
    } catch (e) {
      if (mounted) setState(() => _message = 'Location error: $e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _nearby() async {
    final target = _myLocation ?? _center;
    setState(() {
      _busy = true;
      _message = null;
    });
    try {
      final places = await NearbyService.nearby(
        target.latitude,
        target.longitude,
      );
      if (mounted) {
        setState(() {
          _places = places;
          _message = places.isEmpty
              ? 'ආසන්නයේ ස්ථාන හමු නොවීය (radius 1.2km).'
              : 'ස්ථාන ${places.length} ක් හමු විය (OpenStreetMap).';
        });
      }
    } on IntegrationException catch (e) {
      if (mounted) setState(() => _message = e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _searchPlace() async {
    final q = _search.text.trim();
    if (q.isEmpty) return;
    setState(() {
      _busy = true;
      _message = null;
    });
    try {
      final results = await NearbyService.searchPlace(q);
      if (results.isEmpty) {
        if (mounted) setState(() => _message = 'ප්‍රතිඵල නැත: $q');
        return;
      }
      final first = results.first;
      final target = LatLng(first.lat, first.lon);
      if (mounted) {
        setState(() {
          _center = target;
          _places = results;
          _message = first.name;
        });
        _mapController.move(target, 14);
      }
    } on IntegrationException catch (e) {
      if (mounted) setState(() => _message = e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final app = ref.watch(appStateProvider);
    final tileUrl =
        app.settings['tile_url'] ??
        'https://tile.openstreetmap.org/{z}/{x}/{y}.png';
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.all(8),
          child: Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _search,
                  decoration: const InputDecoration(
                    hintText: 'ස්ථානය සොයන්න Search place/station',
                    border: OutlineInputBorder(),
                    isDense: true,
                  ),
                  onSubmitted: (_) => _searchPlace(),
                ),
              ),
              IconButton(
                icon: const Icon(Icons.search),
                onPressed: _searchPlace,
              ),
            ],
          ),
        ),
        Wrap(
          spacing: 8,
          children: [
            FilledButton.icon(
              icon: const Icon(Icons.my_location),
              label: const Text('මගේ ස්ථානය'),
              onPressed: _busy ? null : _locate,
            ),
            FilledButton.tonalIcon(
              icon: const Icon(Icons.train),
              label: const Text('ආසන්න ස්ථාන/බස් නැවතුම්'),
              onPressed: _busy ? null : _nearby,
            ),
            FilterChip(
              label: const Text('Follow'),
              selected: _follow,
              onSelected: (v) => setState(() => _follow = v),
            ),
          ],
        ),
        const Padding(
          padding: EdgeInsets.symmetric(horizontal: 12, vertical: 4),
          child: Text(
            'Location අවසරය ඉල්ලන්නේ ඔබ බොත්තම එබූ විට පමණි. ඔබේ ස්ථානය '
            'කිසිම තැනකට upload නොවේ; ආසන්න ස්ථාන සෙවීම ඔබ එබූ විට පමණක් '
            'එම ඛණ්ඩාංක Overpass වෙත යැවේ.',
            style: TextStyle(fontSize: 12),
          ),
        ),
        if (_busy) const LinearProgressIndicator(),
        if (_message != null)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
            child: Text(_message!),
          ),
        Expanded(
          child: Stack(
            children: [
              FlutterMap(
                mapController: _mapController,
                options: MapOptions(
                  initialCenter: _center,
                  initialZoom: 13,
                  onPositionChanged: (position, hasGesture) {
                    if (hasGesture && _follow) {
                      setState(() => _follow = false);
                    }
                    _center = position.center;
                  },
                ),
                children: [
                  TileLayer(
                    urlTemplate: tileUrl,
                    userAgentPackageName: 'com.viduranga.mylifeos',
                    maxZoom: 19,
                  ),
                  MarkerLayer(
                    markers: [
                      if (_myLocation != null)
                        Marker(
                          point: _myLocation!,
                          width: 36,
                          height: 36,
                          child: const Icon(
                            Icons.person_pin_circle,
                            color: Colors.blue,
                            size: 34,
                          ),
                        ),
                      for (final p in _places)
                        Marker(
                          point: LatLng(p.lat, p.lon),
                          width: 30,
                          height: 30,
                          child: Icon(
                            p.kind == 'bus_stop'
                                ? Icons.directions_bus
                                : Icons.train,
                            color: p.kind == 'bus_stop'
                                ? Colors.orange
                                : Colors.red,
                            size: 26,
                          ),
                        ),
                    ],
                  ),
                ],
              ),
              const Positioned(
                right: 6,
                bottom: 6,
                child: DecoratedBox(
                  decoration: BoxDecoration(color: Color(0xCCFFFFFF)),
                  child: Padding(
                    padding: EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                    child: Text(
                      '© OpenStreetMap contributors',
                      style: TextStyle(fontSize: 11, color: Colors.black87),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
        if (_places.isNotEmpty)
          SizedBox(
            height: 150,
            child: ListView.builder(
              itemCount: _places.length,
              itemBuilder: (context, i) {
                final p = _places[i];
                final dist = p.distanceMeters == null
                    ? ''
                    : ' · ${p.distanceMeters!.round()}m';
                return ListTile(
                  dense: true,
                  leading: Icon(
                    p.kind == 'bus_stop' ? Icons.directions_bus : Icons.train,
                  ),
                  title: Text(p.name),
                  subtitle: Text('${p.kind}$dist'),
                  onTap: () => _mapController.move(LatLng(p.lat, p.lon), 16),
                );
              },
            ),
          ),
      ],
    );
  }
}

/// Live train status + trains (ODPT). Keyless = Toei coverage; with the
/// user's free ODPT key, more operators. Bus positions (GTFS-Realtime)
/// decoding is documented as a next step; bus stops show on the map.
class OdptLiveTab extends StatefulWidget {
  const OdptLiveTab({super.key});
  @override
  State<OdptLiveTab> createState() => _LiveState();
}

class _LiveState extends State<OdptLiveTab> {
  List<TrainInfo> _info = const [];
  List<LiveTrain> _trains = const [];
  String? _error;
  String? _fetchedAt;
  bool _loading = false;
  bool _hasKey = false;
  String _operatorFilter = 'All';

  @override
  void initState() {
    super.initState();
    SecureKeys.has('transport_api_key').then((v) {
      if (mounted) setState(() => _hasKey = v);
    });
  }

  Future<void> _fetch() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final key = await SecureKeys.get('transport_api_key');
      final challengeKey = await SecureKeys.get('odpt_challenge_key');
      final info = await OdptLiveService.trainInfo(
        key,
        challengeKey: challengeKey,
      );
      List<LiveTrain> trains = const [];
      try {
        trains = await OdptLiveService.trains(key);
      } on IntegrationException {
        // Status still useful if train list endpoint is unavailable.
      }
      if (mounted) {
        setState(() {
          _info = info;
          _trains = trains;
          _fetchedAt = DateTime.now().toString().substring(0, 19);
        });
      }
    } on IntegrationException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Text(
          'සජීවී දුම්රිය තොරතුරු Live trains (ODPT)',
          style: Theme.of(context).textTheme.titleMedium,
        ),
        Text(
          _hasKey
              ? 'ඔබේ ODPT යතුර භාවිතා වේ (වැඩි operators).'
              : 'යතුරක් නැතිව Toei (都営) මාර්ග පමණි. Tokyo Metro ආදිය සඳහා '
                    'Settings → ඒකාබද්ධතා තුළ නොමිලේ ODPT යතුර එක් කරන්න.',
        ),
        const SizedBox(height: 8),
        FilledButton.icon(
          icon: const Icon(Icons.refresh),
          label: const Text('සජීවී තොරතුරු ලබාගන්න Fetch live'),
          onPressed: _loading ? null : _fetch,
        ),
        if (_fetchedAt != null) Text('අවසන් යාවත්කාලීනය: $_fetchedAt'),
        if (!_hasKey)
          Card(
            color: Theme.of(context).colorScheme.secondaryContainer,
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'Tokyo Metro, JR East ආදී සියලු operators සඳහා නොමිලේ '
                    'ODPT යතුරක් එක් කරන්න: developer.odpt.org හි ලියාපදිංචි වී '
                    'අයදුම් කරන්න (අනුමැතියට වැඩ කරන දින ~2ක්), ලැබෙන consumer '
                    'key එක Settings → ඒකාබද්ධතා තුළ අලවන්න. එවිට මෙම ලැයිස්තුවට '
                    'ස්වයංක්‍රීයව එම operators එකතු වේ.',
                  ),
                  FilledButton(
                    onPressed: () => Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (_) => const IntegrationsScreen(),
                      ),
                    ),
                    child: const Text('ODPT යතුර එක් කරන්න'),
                  ),
                ],
              ),
            ),
          ),
        if (_info.isNotEmpty)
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
        if (_loading) const LinearProgressIndicator(),
        if (_error != null) Text(_error!),
        for (final info in _info.where(
          (t) => _operatorFilter == 'All' || t.operator == _operatorFilter,
        ))
          Card(
            child: ListTile(
              leading: const Icon(Icons.train),
              title: Text('${info.operator} ${info.railway}'),
              subtitle: Text('${info.textJa}\n${info.date}'),
            ),
          ),
        if (_trains.isNotEmpty) ...[
          const SizedBox(height: 12),
          Text(
            'ධාවනය වන දුම්රිය Trains (${_trains.length})',
            style: Theme.of(context).textTheme.titleSmall,
          ),
          for (final t in _trains.take(40))
            ListTile(
              dense: true,
              leading: const Icon(Icons.directions_railway),
              title: Text('${t.railway}: ${t.fromStation} → ${t.toStation}'),
              subtitle: Text('ප්‍රමාදය delay: ${t.delaySeconds}s · ${t.date}'),
            ),
        ],
        const SizedBox(height: 12),
        const Text(
          'බස්: නැවතුම් සිතියමේ පෙන්වයි. Toei Bus සජීවී පිහිටීම් '
          '(GTFS-Realtime) decode කිරීම ඊළඟ අදියරයි — බොරු පිහිටීම් නොපෙන්වයි.',
          style: TextStyle(fontSize: 12),
        ),
      ],
    );
  }
}
