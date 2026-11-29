// =============================================================================
// FILE: lib/features/search/presentation/widgets/filter_panel/geo_radius_panel.dart
// LAYER: Presentation Layer (Widget)
// RESPONSIBILITY: PostGIS geolocation search panel with radius slider and real GPS trigger.
// =============================================================================

import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:geolocator/geolocator.dart';
import 'package:findway_mobile/features/search/presentation/bloc/search_bloc.dart';
import 'package:findway_mobile/features/search/presentation/bloc/search_event.dart';

class GeoRadiusPanel extends StatefulWidget {
  final double radiusKm;
  final double? searchLat;
  final double? searchLng;
  final Map<String, dynamic> trans;
  final Function(double newRadius) onRadiusChanged;
  final Function(double lat, double lng) onLocationSet;

  const GeoRadiusPanel({
    required this.radiusKm,
    required this.searchLat,
    required this.searchLng,
    required this.trans,
    required this.onRadiusChanged,
    required this.onLocationSet,
    super.key,
  });

  @override
  State<GeoRadiusPanel> createState() => _GeoRadiusPanelState();
}

class _GeoRadiusPanelState extends State<GeoRadiusPanel> {
  bool _isLocating = false;

  Future<void> _determinePosition() async {
    setState(() => _isLocating = true);

    try {
      // 1. Проверка активности службы геолокации в ОС
      bool serviceEnabled = await Geolocator.isLocationServiceEnabled();
      if (!serviceEnabled) {
        await Geolocator.openLocationSettings();
        serviceEnabled = await Geolocator.isLocationServiceEnabled();
        if (!serviceEnabled) {
          if (mounted) setState(() => _isLocating = false);
          return;
        }
      }

      // 2. Проверка и запрос разрешений приложения
      LocationPermission permission = await Geolocator.checkPermission();
      if (permission == LocationPermission.denied) {
        permission = await Geolocator.requestPermission();
        if (permission == LocationPermission.denied) {
          if (mounted) setState(() => _isLocating = false);
          return;
        }
      }

      if (permission == LocationPermission.deniedForever) {
        await Geolocator.openAppSettings();
        if (mounted) setState(() => _isLocating = false);
        return;
      }

      // 3. Запрос точных GPS координат
      final position = await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(
          accuracy: LocationAccuracy.high,
          timeLimit: Duration(seconds: 10),
        ),
      );

      if (!mounted) return;

      widget.onLocationSet(position.latitude, position.longitude);

      final bloc = context.read<SearchBloc>();
      bloc.add(UpdateFilterValue(filterId: 'search_lat', value: position.latitude));
      bloc.add(UpdateFilterValue(filterId: 'search_lng', value: position.longitude));
      bloc.add(UpdateFilterValue(filterId: 'radius_km', value: widget.radiusKm.round()));
      bloc.add(const PerformSearch());
    } catch (_) {
      // Сбой запроса позиции
    } finally {
      if (mounted) {
        setState(() => _isLocating = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    const Color darkBg = Color(0xFF0F172A);
    const Color orangeAccent = Color(0xFFFF8A00);

    final String titleText = widget.trans['radius_search'] ??
        widget.trans['map_picker.radius_search'] ??
        widget.trans['shared.map_picker.radius_search'] ??
        widget.trans['filters.radius_search'] ??
        'Пошук у радіусі (PostGIS)';

    final String radiusLabelText = widget.trans['radius_label'] ??
        widget.trans['map_picker.radius_label'] ??
        widget.trans['shared.map_picker.radius_label'] ??
        widget.trans['filters.radius_label'] ??
        'Радіус покриття';

    final String kmUnit = widget.trans['km'] ??
        widget.trans['map_picker.km'] ??
        widget.trans['shared.map_picker.km'] ??
        widget.trans['filters.km'] ??
        'км';

    final String btnText = widget.trans['detect_my_location'] ??
        widget.trans['map_picker.detect_my_location'] ??
        widget.trans['shared.map_picker.detect_my_location'] ??
        widget.trans['filters.detect_my_location'] ??
        'Визначити мою геолокацію';

    final String centerPrefix = widget.trans['search_center'] ??
        widget.trans['map_picker.search_center'] ??
        widget.trans['shared.map_picker.search_center'] ??
        widget.trans['filters.search_center'] ??
        'Центр';

    final String noCenterText = widget.trans['no_search_center'] ??
        widget.trans['map_picker.no_search_center'] ??
        widget.trans['shared.map_picker.no_search_center'] ??
        widget.trans['filters.no_search_center'] ??
        'Центр не вибрано';

    final String geoStatusText = (widget.searchLat != null && widget.searchLng != null)
        ? '$centerPrefix: ${widget.searchLat!.toStringAsFixed(3)}, ${widget.searchLng!.toStringAsFixed(3)}'
        : noCenterText;

    return Container(
      margin: const EdgeInsets.only(top: 12),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: darkBg,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: orangeAccent.withValues(alpha: 0.4)),
      ),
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
          const SizedBox(height: 12),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                radiusLabelText,
                style: TextStyle(color: Colors.white.withValues(alpha: 0.7), fontSize: 11),
              ),
              Text(
                '${widget.radiusKm.round()} $kmUnit',
                style: const TextStyle(
                  color: orangeAccent,
                  fontFamily: 'Orbitron',
                  fontSize: 12,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Row(
            children: [
              IconButton(
                onPressed: () {
                  if (widget.radiusKm > 1) {
                    final newRad = widget.radiusKm - 1;
                    widget.onRadiusChanged(newRad);
                    context.read<SearchBloc>().add(UpdateFilterValue(filterId: 'radius_km', value: newRad.round()));
                  }
                },
                icon: const Icon(Icons.remove_circle_outline, color: orangeAccent, size: 20),
              ),
              Expanded(
                child: Slider(
                  value: widget.radiusKm,
                  min: 1,
                  max: 200,
                  divisions: 199,
                  activeColor: orangeAccent,
                  inactiveColor: Colors.white12,
                  onChanged: (val) {
                    widget.onRadiusChanged(val);
                    context.read<SearchBloc>().add(UpdateFilterValue(filterId: 'radius_km', value: val.round()));
                  },
                ),
              ),
              IconButton(
                onPressed: () {
                  if (widget.radiusKm < 200) {
                    final newRad = widget.radiusKm + 1;
                    widget.onRadiusChanged(newRad);
                    context.read<SearchBloc>().add(UpdateFilterValue(filterId: 'radius_km', value: newRad.round()));
                  }
                },
                icon: const Icon(Icons.add_circle_outline, color: orangeAccent, size: 20),
              ),
            ],
          ),
          const SizedBox(height: 8),
          SizedBox(
            width: double.infinity,
            child: OutlinedButton.icon(
              onPressed: _isLocating ? null : _determinePosition,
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
          Text(
            geoStatusText,
            style: const TextStyle(color: Colors.white54, fontSize: 10, fontFamily: 'Monospace'),
          ),
        ],
      ),
    );
  }
}