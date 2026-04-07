import 'package:flutter/material.dart';
import 'route_map.dart';
import 'package:geolocator/geolocator.dart';

class HomeScreen extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text("Driver Dashboard"),
      ),
      body: Center(
        child: ElevatedButton(
          onPressed: () {
            Navigator.push(
              context,
              MaterialPageRoute(builder: (_) => RouteMap()),
            );
          },
          child: Text("Start Delivery"),
        ),
      ),
    );
  }
}