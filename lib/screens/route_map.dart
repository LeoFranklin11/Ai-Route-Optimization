import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import 'package:http/http.dart' as http;
import 'package:geolocator/geolocator.dart';

class RouteMap extends StatefulWidget {
  const RouteMap({Key? key}) : super(key: key);

  @override
  State<RouteMap> createState() => _RouteMapState();
}

class _RouteMapState extends State<RouteMap> {

  final TextEditingController endController = TextEditingController();
  final MapController _mapController = MapController();

  LatLng? startPoint;
  LatLng? endPoint;

  List<LatLng> routePoints = [];

  StreamSubscription<Position>? positionStream;

  bool isLoading = false;

  DateTime lastRerouteTime = DateTime.now();

  // ===============================
  // DISTANCE CALCULATOR
  // ===============================
  double getDistance(LatLng p1, LatLng p2) {
    final Distance distance = Distance();
    return distance(p1, p2); // meters
  }

  // ===============================
  // CHECK ROUTE DEVIATION
  // ===============================
  bool isOffRoute(LatLng currentLocation) {

    if (routePoints.isEmpty) return false;

    double minDistance = double.infinity;

    for (LatLng point in routePoints) {
      double dist = getDistance(currentLocation, point);
      if (dist < minDistance) {
        minDistance = dist;
      }
    }

    print("Distance from route: $minDistance m");

    return minDistance > 50; // threshold
  }

  // ===============================
  // INITIAL LOCATION
  // ===============================
  Future<void> getCurrentLocation() async {

    bool serviceEnabled;
    LocationPermission permission;

    serviceEnabled = await Geolocator.isLocationServiceEnabled();
    if (!serviceEnabled) return;

    permission = await Geolocator.checkPermission();
    if (permission == LocationPermission.denied) {
      permission = await Geolocator.requestPermission();
    }

    if (permission == LocationPermission.deniedForever) return;

    Position position = await Geolocator.getCurrentPosition(
      desiredAccuracy: LocationAccuracy.high,
    );

    setState(() {
      startPoint = LatLng(position.latitude, position.longitude);
    });

    _mapController.move(startPoint!, 15);
  }

  // ===============================
  // LIVE TRACKING + REROUTING
  // ===============================
  void startLiveTracking() {

    positionStream = Geolocator.getPositionStream(
      locationSettings: const LocationSettings(
        accuracy: LocationAccuracy.high,
        distanceFilter: 5,
      ),
    ).listen((Position position) {

      LatLng current = LatLng(position.latitude, position.longitude);

      setState(() {
        startPoint = current;
      });

      print("Live Lat: ${position.latitude}");
      print("Live Lng: ${position.longitude}");

      // 🔥 Route deviation check
      if (endPoint != null && isOffRoute(current)) {

        // avoid frequent API calls
        if (DateTime.now().difference(lastRerouteTime).inSeconds > 10) {

          print("⚠️ OFF ROUTE → Recalculating...");
          lastRerouteTime = DateTime.now();

          getRoute();
        }
      }
    });
  }

  // ===============================
  // PLACE → LAT LNG
  // ===============================
  Future<LatLng?> getLatLngFromPlace(String place) async {

    final url =
        "https://nominatim.openstreetmap.org/search?q=$place&format=json&limit=1";

    final response = await http.get(
      Uri.parse(Uri.encodeFull(url)),
      headers: {"User-Agent": "driver_app"},
    );

    if (response.statusCode == 200) {
      final data = jsonDecode(response.body);

      if (data.isNotEmpty) {
        return LatLng(
          double.parse(data[0]['lat']),
          double.parse(data[0]['lon']),
        );
      }
    }

    return null;
  }

  // ===============================
  // OSRM ROUTE
  // ===============================
  Future<void> getRoute() async {

    if (startPoint == null || endPoint == null) return;

    final url =
        "https://router.project-osrm.org/route/v1/driving/"
        "${startPoint!.longitude},${startPoint!.latitude};"
        "${endPoint!.longitude},${endPoint!.latitude}"
        "?overview=full&geometries=geojson";

    final response = await http.get(Uri.parse(url));

    if (response.statusCode == 200) {

      final data = jsonDecode(response.body);

      List coordinates =
          data['routes'][0]['geometry']['coordinates'];

      setState(() {
        routePoints = coordinates
            .map<LatLng>((p) => LatLng(p[1], p[0]))
            .toList();
      });

      _mapController.fitCamera(
        CameraFit.bounds(
          bounds: LatLngBounds.fromPoints(routePoints),
          padding: const EdgeInsets.all(50),
        ),
      );
    }

    setState(() => isLoading = false);
  }

  // ===============================
  // SEARCH DESTINATION
  // ===============================
  Future<void> searchRoute() async {

    if (startPoint == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text("Waiting for GPS...")),
      );
      return;
    }

    setState(() => isLoading = true);

    final end = await getLatLngFromPlace(endController.text);

    if (end != null) {

      setState(() {
        endPoint = end;
        routePoints.clear();
      });

      await getRoute();

    } else {

      setState(() => isLoading = false);

      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text("Location not found")),
      );
    }
  }

  // ===============================
  // INIT
  // ===============================
  @override
  void initState() {
    super.initState();
    getCurrentLocation();
    startLiveTracking();
  }

  // ===============================
  // DISPOSE
  // ===============================
  @override
  void dispose() {
    positionStream?.cancel();
    endController.dispose();
    super.dispose();
  }

  // ===============================
  // UI
  // ===============================
  @override
  Widget build(BuildContext context) {

    return Scaffold(
      appBar: AppBar(title: const Text("AI Driver Navigation")),

      body: Column(
        children: [

          Padding(
            padding: const EdgeInsets.all(10),
            child: Column(
              children: [

                TextField(
                  controller: endController,
                  decoration: const InputDecoration(
                    labelText: "Enter Destination",
                    border: OutlineInputBorder(),
                  ),
                ),

                const SizedBox(height: 8),

                ElevatedButton(
                  onPressed: searchRoute,
                  child: const Text("Find Route"),
                ),
              ],
            ),
          ),

          Expanded(
            child: FlutterMap(
              mapController: _mapController,
              options: MapOptions(
                initialCenter: const LatLng(11.5, 79.5),
                initialZoom: 6,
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
                        strokeWidth: 5,
                        color: Colors.blue,
                      ),
                    ],
                  ),

                if (startPoint != null)
                  MarkerLayer(
                    markers: [
                      Marker(
                        point: startPoint!,
                        width: 40,
                        height: 40,
                        child: const Icon(
                          Icons.local_shipping,
                          size: 40,
                          color: Colors.green,
                        ),
                      ),
                    ],
                  ),

                if (endPoint != null)
                  MarkerLayer(
                    markers: [
                      Marker(
                        point: endPoint!,
                        width: 40,
                        height: 40,
                        child: const Icon(
                          Icons.location_on,
                          size: 40,
                          color: Colors.red,
                        ),
                      ),
                    ],
                  ),
              ],
            ),
          ),

          if (isLoading)
            const Padding(
              padding: EdgeInsets.all(10),
              child: CircularProgressIndicator(),
            ),
        ],
      ),
    );
  }
}