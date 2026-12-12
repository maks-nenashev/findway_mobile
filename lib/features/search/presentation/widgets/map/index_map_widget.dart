import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:geolocator/geolocator.dart';
import 'package:latlong2/latlong.dart';

class IndexMapWidget extends StatefulWidget {
  final List<dynamic> results;
  final Function(int id, String category)? onMarkerTap;
  final Function(LatLng location, double radiusKm)? onGeoChanged;
  final VoidCallback? onGeoCleared;
  final double? searchLat;
  final double? searchLng;
  final double radiusKm;
  final Map<String, dynamic>? translations;

  const IndexMapWidget({
    super.key,
    required this.results,
    this.onMarkerTap,
    this.onGeoChanged,
    this.onGeoCleared,
    this.searchLat,
    this.searchLng,
    this.radiusKm = 5.0,
    this.translations,
  });

  @override
  State<IndexMapWidget> createState() => _IndexMapWidgetState();
}

class _IndexMapWidgetState extends State<IndexMapWidget> {
  bool _isExpanded = false;
  bool _isLocating = false;
  late double _draftRadiusKm;
  final MapController _mapController = MapController();

  @override
  void initState() {
    super.initState();
    _draftRadiusKm = widget.radiusKm.clamp(1.0, 200.0);
  }

  @override
  void didUpdateWidget(covariant IndexMapWidget oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.radiusKm != widget.radiusKm) {
      _draftRadiusKm = widget.radiusKm.clamp(1.0, 200.0);
    }
  }

  LatLng? get _activeCenter {
    if (widget.searchLat != null && widget.searchLng != null) {
      return LatLng(widget.searchLat!, widget.searchLng!);
    }
    return null;
  }

  void _applyGeoCenter(LatLng point, {bool moveCamera = true}) {
    if (moveCamera) {
      _mapController.move(point, 12.0);
    }
    widget.onGeoChanged?.call(point, _draftRadiusKm);
  }

  Future<void> _getCurrentLocation() async {
    setState(() => _isLocating = true);

    try {
      bool serviceEnabled = await Geolocator.isLocationServiceEnabled();
      if (!serviceEnabled) {
        if (!mounted) return;
        _showGpsDisabledDialog();
        setState(() => _isLocating = false);
        return;
      }

      LocationPermission permission = await Geolocator.checkPermission();
      if (permission == LocationPermission.denied) {
        permission = await Geolocator.requestPermission();
        if (permission == LocationPermission.denied) {
          _showToast("Доступ к геолокации отклонен");
          setState(() => _isLocating = false);
          return;
        }
      }

      if (permission == LocationPermission.deniedForever) {
        _showToast("Геолокация заблокирована в настройках устройства");
        await Geolocator.openAppSettings();
        setState(() => _isLocating = false);
        return;
      }

      final Position position = await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(
          accuracy: LocationAccuracy.high,
          timeLimit: Duration(seconds: 10),
        ),
      );

      if (!mounted) return;

      final userLatLng = LatLng(position.latitude, position.longitude);
      setState(() => _isLocating = false);
      _applyGeoCenter(userLatLng, moveCamera: true);
    } catch (e) {
      debugPrint("[IndexMapWidget] Location Error: $e");
final trans = widget.translations ?? const <String, dynamic>{};
final String errText = trans['filters.location_error'] ?? trans['location_error'] ??
    trans['map_index.location_error'] ??
    trans['map_picker.location_error'] ??
    'Could not determine location';
_showToast(errText);
      if (mounted) setState(() => _isLocating = false);
    }
  }

void _showGpsDisabledDialog() {
  final trans = widget.translations ?? const <String, dynamic>{};
  final String title = trans['filters.gps_disabled_title'] ?? trans['gps_disabled_title'] ??
      trans['map_index.gps_disabled_title'] ??
      trans['map_picker.gps_disabled_title'] ??
      'GPS is disabled';
  final String body = trans['filters.gps_disabled_body'] ?? trans['gps_disabled_body'] ??
      trans['map_index.gps_disabled_body'] ??
      trans['map_picker.gps_disabled_body'] ??
      'Enable location services on your device to search nearby.';
  final String cancelLabel = trans['filters.gps_cancel'] ?? trans['gps_cancel'] ??
      trans['map_index.gps_cancel'] ??
      trans['map_picker.gps_cancel'] ??
      'CANCEL';
  final String enableLabel = trans['filters.gps_enable'] ?? trans['gps_enable'] ??
      trans['map_index.gps_enable'] ??
      trans['map_picker.gps_enable'] ??
      'ENABLE GPS';

  showDialog(
    context: context,
    builder: (dialogContext) => AlertDialog(
      backgroundColor: const Color(0xFF1E293B),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      title: Row(
        children: [
          const Icon(Icons.location_off_rounded, color: Color(0xFFFF8A00)),
          const SizedBox(width: 10),
          Text(title, style: const TextStyle(color: Colors.white, fontSize: 16)),
        ],
      ),
      content: Text(
        body,
        style: const TextStyle(color: Colors.white70, fontSize: 13),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(dialogContext),
          child: Text(cancelLabel, style: const TextStyle(color: Colors.white54)),
        ),
        ElevatedButton(
          style: ElevatedButton.styleFrom(
            backgroundColor: const Color(0xFF00F2FF),
            foregroundColor: const Color(0xFF0F172A),
          ),
          onPressed: () {
            Navigator.pop(dialogContext);
            Geolocator.openLocationSettings();
          },
          child: Text(enableLabel, style: const TextStyle(fontWeight: FontWeight.bold)),
        ),
      ],
    ),
  );
}

  void _showToast(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message),
        backgroundColor: Colors.deepOrange,
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    const Color darkSlate = Color(0xFF1E293B);
    const Color darkBg = Color(0xFF0F172A);
    const Color neonBlue = Color(0xFF00F2FF);
    const Color orangeAccent = Color(0xFFFF8A00);

    final LatLng? center = _activeCenter;

    final validPosts = widget.results.where((p) {
      if (p is! Map) return false;
      final double? lat = double.tryParse(p['lat']?.toString() ?? '');
      final double? lng = double.tryParse(p['lng']?.toString() ?? '');
      if (lat == null || lng == null) return false;

      if (center != null && _draftRadiusKm > 0) {
        final double distanceInMeters = Geolocator.distanceBetween(
          center.latitude,
          center.longitude,
          lat,
          lng,
        );
        return (distanceInMeters / 1000.0) <= _draftRadiusKm;
      }

      return true;
    }).toList();

    LatLng initialCenter = center ?? const LatLng(50.0412, 21.9991);
    if (center == null && validPosts.isNotEmpty) {
      final double? lat = double.tryParse(validPosts.first['lat'].toString());
      final double? lng = double.tryParse(validPosts.first['lng'].toString());
      if (lat != null && lng != null) {
        initialCenter = LatLng(lat, lng);
      }
    }

    final trans = widget.translations ?? const <String, dynamic>{};

    final String toggleMapLabel = trans['toggle_map'] ??
        trans['map_index.toggle_map'] ??
        'Interactive map';

    final String titleText = trans['radius_search'] ??
        trans['map_picker.radius_search'] ??
        trans['shared.map_picker.radius_search'] ??
        trans['filters.radius_search'] ??
        'Пошук у радіусі (PostGIS)';

    final String radiusLabelText = trans['radius_label'] ??
        trans['map_picker.radius_label'] ??
        trans['shared.map_picker.radius_label'] ??
        trans['filters.radius_label'] ??
        'Радіус покриття';

    final String kmUnit = trans['km'] ??
        trans['map_picker.km'] ??
        trans['shared.map_picker.km'] ??
        trans['filters.km'] ??
        'км';

    final String btnText = trans['detect_my_location'] ??
        trans['map_picker.detect_my_location'] ??
        trans['shared.map_picker.detect_my_location'] ??
        trans['filters.detect_my_location'] ??
        'Визначити мою геолокацію';

    final String centerPrefix = trans['search_center'] ??
        trans['map_picker.search_center'] ??
        trans['shared.map_picker.search_center'] ??
        trans['filters.search_center'] ??
        'Центр';

    final String noCenterText = trans['no_search_center'] ??
        trans['map_picker.no_search_center'] ??
        trans['shared.map_picker.no_search_center'] ??
        trans['filters.no_search_center'] ??
        'Центр не вибрано';

    final String geoStatusText = center != null
        ? '$centerPrefix: ${center.latitude.toStringAsFixed(3)}, ${center.longitude.toStringAsFixed(3)}'
        : noCenterText;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          width: double.infinity,
          child: ElevatedButton.icon(
            onPressed: () {
              setState(() {
                _isExpanded = !_isExpanded;
              });
              if (_isExpanded && center == null) {
                _getCurrentLocation();
              }
            },
            icon: const Icon(Icons.map_rounded, color: Color(0xFF0B0F19), size: 18),
            label: Text(
              '🗺️ ${toggleMapLabel.toUpperCase()} (${validPosts.length})',
              style: const TextStyle(
                color: Color(0xFF0B0F19),
                fontFamily: 'Orbitron',
                fontWeight: FontWeight.bold,
                fontSize: 11,
                letterSpacing: 0.8,
              ),
            ),
            style: ElevatedButton.styleFrom(
              backgroundColor: neonBlue,
              padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 16),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(8),
              ),
              elevation: 4,
            ),
          ),
        ),
        AnimatedSize(
          duration: const Duration(milliseconds: 280),
          curve: Curves.easeInOut,
          child: _isExpanded
              ? Container(
                  margin: const EdgeInsets.only(top: 12),
                  decoration: BoxDecoration(
                    color: darkSlate,
                    borderRadius: BorderRadius.circular(18),
                    border: Border.all(color: neonBlue.withValues(alpha: 0.45), width: 1.5),
                    boxShadow: [
                      BoxShadow(
                        color: neonBlue.withValues(alpha: 0.15),
                        blurRadius: 12,
                      ),
                    ],
                  ),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(17),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        SizedBox(
                          height: 260,
                          child: Stack(
                            children: [
                              FlutterMap(
                                mapController: _mapController,
                                options: MapOptions(
                                  initialCenter: initialCenter,
                                  initialZoom: 10.0,
                                  onTap: (_, point) => _applyGeoCenter(point, moveCamera: false),
                                ),
                                children: [
                                  TileLayer(
                                    urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
                                    userAgentPackageName: 'com.findway.findway_mobile',
                                  ),
                                  if (center != null)
                                    CircleLayer(
                                      circles: [
                                        CircleMarker(
                                          point: center,
                                          radius: _draftRadiusKm * 1000,
                                          useRadiusInMeter: true,
                                          color: neonBlue.withValues(alpha: 0.15),
                                          borderColor: neonBlue,
                                          borderStrokeWidth: 2,
                                        ),
                                      ],
                                    ),
                                  MarkerLayer(
                                    markers: [
                                      ...validPosts.map((post) {
                                        final double lat = double.parse(post['lat'].toString());
                                        final double lng = double.parse(post['lng'].toString());

                                        return Marker(
                                          point: LatLng(lat, lng),
                                          width: 40,
                                          height: 40,
                                          child: GestureDetector(
                                            onTap: () {
                                              if (widget.onMarkerTap != null) {
                                                final int id = int.parse(post['id'].toString());
                                                final String category = post['category']?.toString() ?? 'people';
                                                widget.onMarkerTap!(id, category);
                                              }
                                            },
                                            child: Container(
                                              decoration: BoxDecoration(
                                                color: darkBg,
                                                shape: BoxShape.circle,
                                                border: Border.all(color: neonBlue, width: 2),
                                              ),
                                              child: const Icon(
                                                Icons.location_on,
                                                color: orangeAccent,
                                                size: 22,
                                              ),
                                            ),
                                          ),
                                        );
                                      }),
                                      if (center != null)
                                        Marker(
                                          point: center,
                                          width: 24,
                                          height: 24,
                                          child: Container(
                                            decoration: BoxDecoration(
                                              color: neonBlue,
                                              shape: BoxShape.circle,
                                              border: Border.all(color: Colors.white, width: 3),
                                              boxShadow: [
                                                BoxShadow(
                                                  color: neonBlue.withValues(alpha: 0.6),
                                                  blurRadius: 10,
                                                  spreadRadius: 2,
                                                ),
                                              ],
                                            ),
                                          ),
                                        ),
                                    ],
                                  ),
                                ],
                              ),
                              Positioned(
                                right: 12,
                                bottom: 12,
                                child: FloatingActionButton.small(
                                  heroTag: 'index_map_gps_btn',
                                  backgroundColor: darkBg,
                                  foregroundColor: neonBlue,
                                  elevation: 4,
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(10),
                                    side: const BorderSide(color: neonBlue, width: 1),
                                  ),
                                  onPressed: _isLocating ? null : _getCurrentLocation,
                                  child: _isLocating
                                      ? const SizedBox(
                                          width: 18,
                                          height: 18,
                                          child: CircularProgressIndicator(
                                            color: neonBlue,
                                            strokeWidth: 2,
                                          ),
                                        )
                                      : const Icon(Icons.my_location_rounded, size: 20),
                                ),
                              ),
                            ],
                          ),
                        ),
                        Container(
                          padding: const EdgeInsets.all(16),
                          color: darkBg,
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                titleText.toUpperCase(),
                                style: const TextStyle(
                                  color: orangeAccent,
                                  fontFamily: 'Orbitron',
                                  fontSize: 10,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                              const SizedBox(height: 10),
                              Row(
                                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                children: [
                                  Text(
                                    radiusLabelText,
                                    style: TextStyle(color: Colors.white.withValues(alpha: 0.7), fontSize: 11),
                                  ),
                                  Text(
                                    '${_draftRadiusKm.round()} $kmUnit',
                                    style: const TextStyle(
                                      color: orangeAccent,
                                      fontFamily: 'Orbitron',
                                      fontSize: 12,
                                      fontWeight: FontWeight.bold,
                                    ),
                                  ),
                                ],
                              ),
                              Row(
                                children: [
                                  IconButton(
                                    onPressed: () {
                                      if (_draftRadiusKm > 1) {
                                        final newRad = (_draftRadiusKm - 1).clamp(1.0, 200.0);
                                        setState(() => _draftRadiusKm = newRad);
                                        final target = center ?? initialCenter;
                                        widget.onGeoChanged?.call(target, newRad);
                                      }
                                    },
                                    icon: const Icon(Icons.remove_circle_outline, color: orangeAccent, size: 20),
                                  ),
                                  Expanded(
                                    child: Slider(
                                      value: _draftRadiusKm,
                                      min: 1,
                                      max: 200,
                                      divisions: 199,
                                      activeColor: orangeAccent,
                                      inactiveColor: Colors.white12,
                                      onChanged: (val) => setState(() => _draftRadiusKm = val),
                                      onChangeEnd: (val) {
                                        final target = center ?? initialCenter;
                                        widget.onGeoChanged?.call(target, val);
                                      },
                                    ),
                                  ),
                                  IconButton(
                                    onPressed: () {
                                      if (_draftRadiusKm < 200) {
                                        final newRad = (_draftRadiusKm + 1).clamp(1.0, 200.0);
                                        setState(() => _draftRadiusKm = newRad);
                                        final target = center ?? initialCenter;
                                        widget.onGeoChanged?.call(target, newRad);
                                      }
                                    },
                                    icon: const Icon(Icons.add_circle_outline, color: orangeAccent, size: 20),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 6),
                              SizedBox(
                                width: double.infinity,
                                child: OutlinedButton.icon(
                                  onPressed: _isLocating ? null : _getCurrentLocation,
                                  icon: _isLocating
                                      ? const SizedBox(
                                          width: 14,
                                          height: 14,
                                          child: CircularProgressIndicator(strokeWidth: 2, color: orangeAccent),
                                        )
                                      : const Icon(Icons.my_location, size: 16),
                                  label: Text(
                                    btnText.toUpperCase(),
                                    style: const TextStyle(fontFamily: 'Orbitron', fontSize: 10),
                                  ),
                                  style: OutlinedButton.styleFrom(
                                    foregroundColor: orangeAccent,
                                    side: const BorderSide(color: orangeAccent),
                                  ),
                                ),
                              ),
                              const SizedBox(height: 6),
                              Row(
                                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                children: [
                                  Expanded(
                                    child: Text(
                                      geoStatusText,
                                      style: const TextStyle(
                                        color: Colors.white54,
                                        fontSize: 10,
                                        fontFamily: 'Monospace',
                                      ),
                                    ),
                                  ),
                                  if (center != null && widget.onGeoCleared != null)
                                    GestureDetector(
                                      onTap: widget.onGeoCleared,
                                      child: const Padding(
                                        padding: EdgeInsets.only(left: 8),
                                        child: Icon(Icons.close_rounded, color: Colors.white54, size: 16),
                                      ),
                                    ),
                                ],
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                )
              : const SizedBox.shrink(),
        ),
      ],
    );
  }
}