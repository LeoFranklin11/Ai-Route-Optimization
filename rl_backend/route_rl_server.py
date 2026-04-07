from flask import Flask, request, jsonify
import requests
import numpy as np

app = Flask(__name__)

# Load RL table if available
try:
    Q = np.load("q_table.npy")
except Exception:
    Q = np.zeros((16, 4))

# Global destination
DEST_LAT = None
DEST_LNG = None


def get_state_from_coords(lat, lng):
    return int((lat + lng) % 16)


@app.route('/')
def home():
    return "RL + OSRM Server Running 🚀"


# 🔥 Search place by name
@app.route('/search-place', methods=['POST'])
def search_place():
    try:
        data = request.json or {}
        query = data.get("query")

        if not query:
            return jsonify({"error": "Query is required"}), 400

        url = "https://nominatim.openstreetmap.org/search"
        params = {
            "q": query,
            "format": "json",
            "limit": 1
        }

        headers = {
            "User-Agent": "driver_app_backend/1.0"
        }

        response = requests.get(url, params=params, headers=headers, timeout=10)
        response.raise_for_status()

        results = response.json()

        if not results:
            return jsonify({"error": "Place not found"}), 404

        return jsonify({
            "lat": float(results[0]["lat"]),
            "lng": float(results[0]["lon"]),
            "display_name": results[0]["display_name"]
        })

    except Exception as e:
        print("SEARCH ERROR:", e)
        return jsonify({"error": str(e)}), 500


# 🔥 Set destination
@app.route('/set-destination', methods=['POST'])
def set_destination():
    global DEST_LAT, DEST_LNG
    data = request.json or {}

    DEST_LAT = data.get('dest_lat')
    DEST_LNG = data.get('dest_lng')

    if DEST_LAT is None or DEST_LNG is None:
        return jsonify({"error": "dest_lat and dest_lng are required"}), 400

    print("DESTINATION SET:", DEST_LAT, DEST_LNG)

    return jsonify({
        "message": "Destination set successfully",
        "dest_lat": DEST_LAT,
        "dest_lng": DEST_LNG
    })


# 🔥 Get route + instructions + ETA
@app.route('/get-route', methods=['POST'])
def get_route():
    global DEST_LAT, DEST_LNG

    try:
        if DEST_LAT is None or DEST_LNG is None:
            return jsonify({"error": "Destination not set yet"}), 400

        data = request.json or {}
        lat = data['lat']
        lng = data['lng']

        url = (
            f"http://router.project-osrm.org/route/v1/driving/"
            f"{lng},{lat};{DEST_LNG},{DEST_LAT}"
            f"?overview=full&geometries=geojson&steps=true"
        )

        print("FROM:", lat, lng)
        print("TO:", DEST_LAT, DEST_LNG)
        print("OSRM URL:", url)

        response = requests.get(url, timeout=15)
        response.raise_for_status()
        osrm_data = response.json()

        print("OSRM RESPONSE RECEIVED")

        if 'routes' not in osrm_data or len(osrm_data['routes']) == 0:
            return jsonify({"error": "No route found"}), 400

        route_data = osrm_data['routes'][0]
        route = route_data['geometry']['coordinates']

        if len(route) < 2:
            return jsonify({"error": "Route too short"}), 400

        # 🔥 Total ETA and distance
        total_distance_m = route_data.get("distance", 0)
        total_duration_s = route_data.get("duration", 0)

        remaining_distance_km = round(total_distance_m / 1000, 2)

        total_duration_s = int(total_duration_s)
        hours = total_duration_s // 3600
        minutes = (total_duration_s % 3600) // 60

        if hours > 0:
            eta_text = f"{hours} hr {minutes} min"
        else:
            eta_text = f"{minutes} min"

        print("ETA:", eta_text)
        print("DISTANCE LEFT:", remaining_distance_km, "km")

        # RL logic
        state = get_state_from_coords(lat, lng)
        action = int(np.argmax(Q[state]))
        safe_index = min(max(action, 1), len(route) - 1)
        next_point = route[safe_index]

        # Sample route for app
        sampled_route = route[::10]
        full_route = [{"lat": p[1], "lng": p[0]} for p in sampled_route]

        # 🔥 Turn-by-turn instruction
        instruction = "Continue straight"
        distance_to_step = 0

        try:
            steps = route_data['legs'][0]['steps']
            if steps and len(steps) > 0:
                step = steps[0]
                maneuver = step.get("maneuver", {})
                step_type = maneuver.get("type", "continue")
                modifier = maneuver.get("modifier", "")

                if step_type == "turn":
                    instruction = f"Turn {modifier}"
                elif step_type == "depart":
                    instruction = "Start driving"
                elif step_type == "arrive":
                    instruction = "You have arrived"
                elif step_type == "roundabout":
                    instruction = "Enter roundabout"
                else:
                    instruction = step_type.replace("_", " ").title()

                distance_to_step = round(step.get("distance", 0), 1)
        except Exception as e:
            print("STEP EXTRACTION ERROR:", e)

        return jsonify({
            "next_lat": next_point[1],
            "next_lng": next_point[0],
            "action": action,
            "route": full_route,
            "instruction": instruction,
            "distance_to_step": distance_to_step,
            "eta_text": eta_text,
            "remaining_distance_km": remaining_distance_km
        })

    except Exception as e:
        print("SERVER ERROR:", e)
        return jsonify({"error": str(e)}), 500


if __name__ == '__main__':
    app.run(host='0.0.0.0', port=5000, debug=True)