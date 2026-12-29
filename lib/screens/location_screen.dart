import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:latlong2/latlong.dart';
import 'package:url_launcher/url_launcher.dart';

import '../e2ee/e2ee_media.dart';
import '../models/message_model.dart';
import '../providers/providers.dart';
import '../services/live_location_service.dart';
import '../theme/app_theme.dart';
import '../utils/helpers.dart';

/// What the location screen needs.
class LocationArgs {
  const LocationArgs({
    required this.chatId,
    required this.isGroup,
    required this.messageId,
    required this.title,
    this.key,
  });

  final String chatId;
  final bool isGroup;
  final String messageId;
  final String title;

  /// Encrypted chats: the key that opens the sealed place.
  final Uint8List? key;
}

/// A shared place on a map. A LIVE location moves while the sender keeps sharing.
class LocationScreen extends ConsumerStatefulWidget {
  const LocationScreen({super.key, required this.args});

  final LocationArgs args;

  @override
  ConsumerState<LocationScreen> createState() => _LocationScreenState();
}

class _LocationScreenState extends ConsumerState<LocationScreen> {
  final MapController _map = MapController();
  LatLng? _last;

  Future<LatLng?> _place(MessageModel m) async {
    if (m.locEnc.isNotEmpty) {
      final key = widget.args.key;
      if (key == null) return null;
      final data = await E2eeMedia.openJson(m.locEnc, key);
      final lat = (data?['lat'] as num?)?.toDouble();
      final lng = (data?['lng'] as num?)?.toDouble();
      return lat == null || lng == null ? null : LatLng(lat, lng);
    }
    final lat = m.lat;
    final lng = m.lng;
    return lat == null || lng == null ? null : LatLng(lat, lng);
  }

  Future<void> _openInMaps(LatLng p) async {
    final geo = Uri.parse('geo:${p.latitude},${p.longitude}?q=${p.latitude},${p.longitude}');
    final web = Uri.parse('https://www.google.com/maps/search/?api=1&query=${p.latitude},${p.longitude}');
    try {
      if (!await launchUrl(geo, mode: LaunchMode.externalApplication)) {
        await launchUrl(web, mode: LaunchMode.externalApplication);
      }
    } catch (_) {
      try {
        await launchUrl(web, mode: LaunchMode.externalApplication);
      } catch (_) {
        if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('No app can open the map.')));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final args = widget.args;
    final me = ref.watch(currentUidProvider);
    final fs = ref.watch(firestoreServiceProvider);
    return Scaffold(
      appBar: AppBar(title: Text(args.title)),
      body: StreamBuilder<MessageModel?>(
        stream: fs.messageStream(args.chatId, args.messageId, isGroup: args.isGroup),
        builder: (context, snapshot) {
          final m = snapshot.data;
          if (m == null) {
            return Center(
              child: snapshot.connectionState == ConnectionState.waiting
                  ? const CircularProgressIndicator()
                  : const Text('This location is not available any more.'),
            );
          }
          return FutureBuilder<LatLng?>(
            future: _place(m),
            builder: (context, placeSnapshot) {
              final place = placeSnapshot.data ?? _last;
              if (place == null) {
                return Center(
                  child: placeSnapshot.connectionState == ConnectionState.waiting
                      ? const CircularProgressIndicator()
                      : const Text('The place could not be read.'),
                );
              }
              if (_last != place) {
                final moved = _last != null;
                _last = place;
                if (moved) {
                  WidgetsBinding.instance.addPostFrameCallback((_) {
                    if (mounted) _map.move(place, _map.camera.zoom);
                  });
                }
              }
              final mine = m.senderId == me;
              final status = !m.live
                  ? 'Shared location'
                  : (m.isLiveActive
                      ? 'Live until ${formatClock(m.liveUntil!)}'
                      : 'Live location ended');
              return Column(
                children: [
                  Expanded(
                    child: FlutterMap(
                      mapController: _map,
                      options: MapOptions(initialCenter: place, initialZoom: 16),
                      children: [
                        TileLayer(
                          urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
                          userAgentPackageName: 'com.saad.saadchat',
                        ),
                        MarkerLayer(
                          markers: [
                            Marker(
                              point: place,
                              width: 46,
                              height: 46,
                              child: const Icon(Icons.location_on, color: Colors.red, size: 46),
                            ),
                          ],
                        ),
                        const SimpleAttributionWidget(source: Text('OpenStreetMap contributors')),
                      ],
                    ),
                  ),
                  Container(
                    color: AppColors.surface(context),
                    padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
                    child: SafeArea(
                      top: false,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Text(status, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
                          const SizedBox(height: 4),
                          Text(
                            '${place.latitude.toStringAsFixed(5)}, ${place.longitude.toStringAsFixed(5)}',
                            style: TextStyle(color: AppColors.subtext(context)),
                          ),
                          const SizedBox(height: 10),
                          Row(
                            children: [
                              Expanded(
                                child: OutlinedButton.icon(
                                  onPressed: () => _openInMaps(place),
                                  icon: const Icon(Icons.map_outlined),
                                  label: const Text('Open in Maps'),
                                ),
                              ),
                              if (mine && m.isLiveActive) ...[
                                const SizedBox(width: 10),
                                Expanded(
                                  child: ElevatedButton.icon(
                                    onPressed: () async {
                                      await LiveLocationService.instance.stop(m.id);
                                      // If this phone was not the one sharing (app restarted), end it directly.
                                      try {
                                        await fs.updateLiveLocation(args.chatId, m.id, {'liveEnded': true}, isGroup: args.isGroup);
                                      } catch (_) {}
                                    },
                                    style: ElevatedButton.styleFrom(backgroundColor: Colors.red),
                                    icon: const Icon(Icons.stop_circle_outlined),
                                    label: const Text('Stop sharing'),
                                  ),
                                ),
                              ],
                            ],
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              );
            },
          );
        },
      ),
    );
  }
}
