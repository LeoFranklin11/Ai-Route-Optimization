import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import 'package:geolocator/geolocator.dart';
import 'package:http/http.dart' as http;

import '../services/api_service.dart';

class HomePage extends StatefulWidget {
  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  LatLng? currentLocation;
  LatLng? nextPoint;
  List<LatLng> routePoints = [];

  final MapController _mapController = MapController();
  StreamSubscription<Position>? _positionSubscription;

  bool mapReady = false;
  bool navigationStarted = false;
  bool isLoading = false;

  String instruction = "Search a destination to start";
  double distanceToStep = 0;
  String etaText = "--";
  double remainingDistanceKm = 0;

  final TextEditingController searchController = TextEditingController();

  @override
  void initState() {
    super.initState();
    startTracking();
  }

  Future<void> setDestinationOnServer(double destLat, double destLng) async {
    final url = Uri.parse("${ApiService.baseUrl}/set-destination");

    final response = await http.post(
      url,
      headers: {"Content-Type": "application/json"},
      body: jsonEncode({
        "dest_lat": destLat,
        "dest_lng": destLng,
      }),
    ).timeout(const Duration(seconds: 10));

    if (response.statusCode != 200) {
      throw Exception("Failed to set destination");
    }
  }

  Future<void> fetchRouteNow() async {
    if (currentLocation == null) return;

    try {
      setState(() => isLoading = true);

      final data = await ApiService.getRoute(
        currentLocation!.latitude,
        currentLocation!.longitude,
      );

      print("API RESPONSE: $data");

      final List<dynamic> route = data['route'] ?? [];

      setState(() {
        if (data['next_lat'] != null && data['next_lng'] != null) {
          nextPoint = LatLng(data['next_lat'], data['next_lng']);
        }

        routePoints = route
            .map((p) => LatLng(
                  (p['lat'] as num).toDouble(),
                  (p['lng'] as num).toDouble(),
                ))
            .toList();

        instruction = data['instruction'] ?? "Continue straight";
        distanceToStep = (data['distance_to_step'] ?? 0).toDouble();
        etaText = data['eta_text'] ?? "--";
        remainingDistanceKm =
            (data['remaining_distance_km'] ?? 0).toDouble();
      });
    } catch (e) {
      print("Route fetch error: $e");
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text("Route fetch failed: $e")),
      );
    } finally {
      if (mounted) setState(() => isLoading = false);
    }
  }

  Future<void> searchPlaceAndNavigate() async {
    final query = searchController.text.trim();

    if (query.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text("Enter a destination")),
      );
      return;
    }

    try {
      setState(() => isLoading = true);

      final response = await http.post(
        Uri.parse("${ApiService.baseUrl}/search-place"),
        headers: {"Content-Type": "application/json"},
        body: jsonEncode({"query": query}),
      );

      final data = jsonDecode(response.body);

      if (response.statusCode != 200) {
        throw Exception(data["error"] ?? "Place not found");
      }

      final lat = data['lat'];
      final lng = data['lng'];

      print("SEARCH RESULT: $lat, $lng");

      await setDestinationOnServer(lat, lng);

      setState(() {
        navigationStarted = true;
        routePoints.clear();
        nextPoint = null;
      });

      await fetchRouteNow();

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text("Navigating to $query")),
      );
    } catch (e) {
      print("Search error: $e");
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text("Search failed: $e")),
      );
    } finally {
      if (mounted) setState(() => isLoading = false);
    }
  }

  void startTracking() async {
    await Geolocator.requestPermission();

    _positionSubscription = Geolocator.getPositionStream(
      locationSettings: const LocationSettings(
        accuracy: LocationAccuracy.high,
        distanceFilter: 10,
      ),
    ).listen((Position position) async {
      final current = LatLng(position.latitude, position.longitude);

      if (!mounted) return;

      setState(() {
        currentLocation = current;
      });

      if (mapReady) {
        _mapController.move(current, 14);
      }

      if (navigationStarted) {
        await fetchRouteNow();
      }
    });
  }

  @override
  void dispose() {
    _positionSubscription?.cancel();
    searchController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text("Navigation App"),
      ),
      body: currentLocation == null
          ? const Center(child: CircularProgressIndicator())
          : Stack(
              children: [
                FlutterMap(
                  mapController: _mapController,
                  options: MapOptions(
                    initialCenter: currentLocation!,
                    initialZoom: 14,
                    onMapReady: () {
                      mapReady = true;
                    },
                  ),
                  children: [
                    TileLayer(
                      urlTemplate:
                          "https://tile.openstreetmap.org/{z}/{x}/{y}.png",
                      userAgentPackageName: "com.example.driver_app",
                    ),
                    if (routePoints.isNotEmpty)
                      PolylineLayer(
                        polylines: [
                          Polyline(
                            points: routePoints,
                            strokeWidth: 4,
                          ),
                        ],
                      ),
                    MarkerLayer(
                      markers: [
                        Marker(
                          point: currentLocation!,
                          width: 50,
                          height: 50,
                          child: const Icon(Icons.navigation, size: 35),
                        ),
                        if (nextPoint != null)
                          Marker(
                            point: nextPoint!,
                            width: 50,
                            height: 50,
                            child: const Icon(Icons.flag, size: 35),
                          ),
                      ],
                    ),
                  ],
                ),

                Positioned(
                  top: 20,
                  left: 16,
                  right: 16,
                  child: Card(
                    elevation: 8,
                    child: Padding(
                      padding: const EdgeInsets.all(12),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            instruction,
                            style: const TextStyle(
                              fontSize: 20,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                          const SizedBox(height: 6),
                          Text(
                            "${distanceToStep.toStringAsFixed(0)} m ahead",
                            style: const TextStyle(fontSize: 16),
                          ),
                          const SizedBox(height: 8),
                          Text(
                            "ETA: $etaText",
                            style: const TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                          Text(
                            "Distance left: ${remainingDistanceKm.toStringAsFixed(1)} km",
                            style: const TextStyle(fontSize: 15),
                          ),
                          const SizedBox(height: 12),
                          TextField(
                            controller: searchController,
                            decoration: const InputDecoration(
                              labelText: "Search Destination (e.g. Madurai)",
                              prefixIcon: Icon(Icons.search),
                              border: OutlineInputBorder(),
                            ),
                          ),
                          const SizedBox(height: 12),
                          ElevatedButton(
                            onPressed: isLoading ? null : searchPlaceAndNavigate,
                            child: Text(
                              isLoading ? "Searching..." : "Start Navigation",
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ],
            ),
    );
  }
}