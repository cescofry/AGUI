#!/usr/bin/env python3
"""
CityCab v0.4 — Native-First AGUI Backend Service (Google Cloud Run / Local).

Pure Python 3 stdlib HTTP/JSON server (`ThreadingHTTPServer`):
- Zero pip installs, cold-starts in <150ms on Cloud Run.
- Dynamic base URL from PUBLIC_BASE_URL or X-Forwarded-Proto + Host.
- ETag + If-None-Match -> 304 Not Modified on /app and /blocks/<id>.json.
- X-AGUI-Cached-Blocks optimization on /trips/<rideId>.
- Thread-safe stateful ride engine with Idempotency-Key deduplication.
"""

from __future__ import annotations

import copy
import hashlib
import json
import math
import os
import re
import signal
import sys
import threading
import uuid
from datetime import datetime, timezone
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path
from typing import Any, Dict, List, Optional, Tuple
from urllib.parse import parse_qs, urlparse

APP_ID = "city-cab-v04"
BASE_DIR = Path(__file__).resolve().parent
BLOCKS_DIR = BASE_DIR / "blocks"
BLOCK_ID_RE = re.compile(r"^[a-zA-Z0-9_-]+$")

# Curated San Francisco locations
PLACES: List[Dict[str, Any]] = [
    {
        "id": "union_sq",
        "name": "Union Square",
        "address": "333 Post St, San Francisco",
        "category": "Downtown",
        "icon": "building.2.fill",
        "latitude": 37.7879,
        "longitude": -122.4074,
        "keywords": "shopping hotel downtown center market",
    },
    {
        "id": "sfo_t2",
        "name": "SFO Airport — Terminal 2",
        "address": "San Francisco International Airport",
        "category": "Airport",
        "icon": "airplane",
        "latitude": 37.6165,
        "longitude": -122.3858,
        "keywords": "airport flight sfo terminal plane departures",
    },
    {
        "id": "ferry_bldg",
        "name": "Ferry Building",
        "address": "1 Ferry Building, Embarcadero",
        "category": "Waterfront",
        "icon": "ferry.fill",
        "latitude": 37.7955,
        "longitude": -122.3937,
        "keywords": "embarcadero market pier bay ferry food",
    },
    {
        "id": "caltrain",
        "name": "Caltrain 4th & King",
        "address": "700 4th St, SoMa",
        "category": "Transit",
        "icon": "tram.fill",
        "latitude": 37.7764,
        "longitude": -122.3943,
        "keywords": "train station soma transit commute silicon valley",
    },
    {
        "id": "chase_center",
        "name": "Chase Center",
        "address": "1 Warriors Way, Mission Bay",
        "category": "Venue",
        "icon": "sportscourt.fill",
        "latitude": 37.7680,
        "longitude": -122.3877,
        "keywords": "arena concert basketball warriors mission bay",
    },
    {
        "id": "mission_dolores",
        "name": "Mission Dolores Park",
        "address": "Dolores St & 19th St, Mission",
        "category": "Park",
        "icon": "leaf.fill",
        "latitude": 37.7596,
        "longitude": -122.4269,
        "keywords": "park mission sunny hills picnic",
    },
    {
        "id": "gg_vista",
        "name": "Golden Gate Welcome Center",
        "address": "Golden Gate Bridge South Vista",
        "category": "Landmark",
        "icon": "binoculars.fill",
        "latitude": 37.8078,
        "longitude": -122.4750,
        "keywords": "bridge landmark vista presidio scenic",
    },
    {
        "id": "fishermans_wharf",
        "name": "Fisherman's Wharf",
        "address": "Pier 39, Beach St",
        "category": "Waterfront",
        "icon": "water.waves",
        "latitude": 37.8087,
        "longitude": -122.4098,
        "keywords": "pier 39 wharf seafood waterfront",
    },
    {
        "id": "ucsf_med",
        "name": "UCSF Parnassus Medical",
        "address": "505 Parnassus Ave, Inner Sunset",
        "category": "Medical",
        "icon": "cross.case.fill",
        "latitude": 37.7631,
        "longitude": -122.4586,
        "keywords": "hospital clinic medical ucsf parnassus",
    },
    {
        "id": "presidio_tunnel",
        "name": "Presidio Tunnel Tops",
        "address": "210 Lincoln Blvd, Presidio",
        "category": "Park",
        "icon": "tree.fill",
        "latitude": 37.8027,
        "longitude": -122.4582,
        "keywords": "park presidio bay view outdoors",
    },
]

PLACES_BY_ID: Dict[str, Dict[str, Any]] = {p["id"]: p for p in PLACES}

TIER_CONFIG: List[Dict[str, Any]] = [
    {
        "id": "economy",
        "name": "CityGo",
        "tagline": "Affordable everyday rides",
        "icon": "car.fill",
        "seats": 4,
        "base_fare": 3.50,
        "per_km": 1.65,
        "per_min": 0.35,
        "service_fee": 2.50,
        "eta_min": 3,
        "driver": {
            "name": "Marcus Vance",
            "rating": "4.94",
            "vehicle": "Toyota Camry Hybrid",
            "plate": "7XKL291",
        },
    },
    {
        "id": "comfort",
        "name": "CityComfort",
        "tagline": "Quiet EVs with extra legroom",
        "icon": "bolt.car.fill",
        "seats": 4,
        "base_fare": 5.00,
        "per_km": 2.20,
        "per_min": 0.45,
        "service_fee": 3.00,
        "eta_min": 4,
        "driver": {
            "name": "Priya Nair",
            "rating": "4.98",
            "vehicle": "Tesla Model Y",
            "plate": "8EVB402",
        },
    },
    {
        "id": "executive",
        "name": "CityBlack",
        "tagline": "Premium sedans, top-rated chauffeurs",
        "icon": "star.circle.fill",
        "seats": 4,
        "base_fare": 9.50,
        "per_km": 3.40,
        "per_min": 0.65,
        "service_fee": 4.50,
        "eta_min": 6,
        "driver": {
            "name": "Elena Rostova",
            "rating": "4.99",
            "vehicle": "Mercedes-Benz E-Class",
            "plate": "9LUX118",
        },
    },
]

TIER_BY_ID: Dict[str, Dict[str, Any]] = {t["id"]: t for t in TIER_CONFIG}


def haversine_km(lat1: float, lng1: float, lat2: float, lng2: float) -> float:
    r = 6371.0
    p1 = math.radians(lat1)
    p2 = math.radians(lat2)
    dp = math.radians(lat2 - lat1)
    dl = math.radians(lng2 - lng1)
    a = math.sin(dp / 2.0) ** 2 + math.cos(p1) * math.cos(p2) * math.sin(dl / 2.0) ** 2
    c = 2.0 * math.atan2(math.sqrt(a), math.sqrt(max(0.0, 1.0 - a)))
    return max(1.2, r * c)


def bearing_degrees(lat1: float, lng1: float, lat2: float, lng2: float) -> float:
    p1 = math.radians(lat1)
    p2 = math.radians(lat2)
    dl = math.radians(lng2 - lng1)
    y = math.sin(dl) * math.cos(p2)
    x = math.cos(p1) * math.sin(p2) - math.sin(p1) * math.cos(p2) * math.cos(dl)
    deg = math.degrees(math.atan2(y, x))
    return round((deg + 360.0) % 360.0, 1)


def interpolate_route(
    lat1: float, lng1: float, lat2: float, lng2: float, segments: int = 6
) -> List[Dict[str, float]]:
    """Builds a gentle urban-curved polyline between two coordinates."""
    coords: List[Dict[str, float]] = []
    dlat = lat2 - lat1
    dlng = lng2 - lng1
    for i in range(segments + 1):
        t = i / segments
        # Subtle perpendicular curve so city routes look natural on the map
        bend = math.sin(math.pi * t) * 0.08
        lat = lat1 + dlat * t + (-dlng * bend)
        lng = lng1 + dlng * t + (dlat * bend)
        coords.append({"latitude": round(lat, 6), "longitude": round(lng, 6)})
    return coords


def format_usd(amount: float) -> str:
    return f"${amount:.2f}"


def safe_float(value: Any, fallback: float) -> float:
    try:
        return float(value)
    except (TypeError, ValueError):
        return fallback


def compute_etag(raw_bytes: bytes) -> str:
    return f'"{hashlib.sha256(raw_bytes).hexdigest()[:16]}"'


def etag_matches(if_none_match: Optional[str], etag: str) -> bool:
    if not if_none_match:
        return False
    tokens = [tok.strip() for tok in if_none_match.split(",")]
    for tok in tokens:
        if tok == "*" or tok == etag or tok == f"W/{etag}":
            return True
    return False


def resolve_base_url(handler: BaseHTTPRequestHandler) -> str:
    override = os.environ.get("PUBLIC_BASE_URL", "").strip().rstrip("/")
    if override:
        return override
    proto = handler.headers.get("X-Forwarded-Proto", "http").split(",")[0].strip()
    host = handler.headers.get("Host", "").strip()
    if not host:
        port = os.environ.get("PORT", "8080")
        host = f"127.0.0.1:{port}"
    return f"{proto}://{host}"


def parse_cached_blocks(header_val: Optional[str]) -> set[str]:
    if not header_val:
        return set()
    return {tok.strip() for tok in header_val.split(",") if tok.strip()}


def make_pickup_marker(pickup: Dict[str, Any]) -> Dict[str, Any]:
    return {
        "id": "pickup",
        "title": pickup["name"],
        "subtitle": "Pickup",
        "latitude": pickup["latitude"],
        "longitude": pickup["longitude"],
        "systemImage": "figure.wave",
        "tint": "#16A34A",
        "style": "pill",
    }


def make_dropoff_marker(dropoff: Dict[str, Any]) -> Dict[str, Any]:
    return {
        "id": "dropoff",
        "title": dropoff["name"],
        "subtitle": "Dropoff",
        "latitude": dropoff["latitude"],
        "longitude": dropoff["longitude"],
        "systemImage": "flag.checkered",
        "tint": "#DC2626",
        "style": "pill",
    }


def make_driver_marker(
    driver_name: str,
    plate: str,
    lat: float,
    lng: float,
    heading: float,
) -> Dict[str, Any]:
    return {
        "id": "driver",
        "title": driver_name,
        "subtitle": plate,
        "latitude": round(lat, 6),
        "longitude": round(lng, 6),
        "systemImage": "car.fill",
        "tint": "#111827",
        "heading": heading,
        "style": "icon",
    }


class TaxiStore:
    """Thread-safe in-memory ride state store with Idempotency-Key deduplication."""

    def __init__(self) -> None:
        self._lock = threading.Lock()
        self.rides: Dict[str, Dict[str, Any]] = {}
        self.idempotency: Dict[str, Dict[str, Any]] = {}
        self.trip_history: List[Dict[str, Any]] = []

    def search_places(self, query: str) -> List[Dict[str, Any]]:
        q = query.strip().lower()
        results: List[Dict[str, Any]] = []
        for p in PLACES:
            haystack = f"{p['name']} {p['address']} {p['category']} {p['keywords']}".lower()
            if not q or q in haystack:
                results.append(
                    {
                        "id": p["id"],
                        "name": p["name"],
                        "address": p["address"],
                        "category": p["category"],
                        "icon": p["icon"],
                        "latitude": p["latitude"],
                        "longitude": p["longitude"],
                    }
                )
        return results

    def resolve_point(
        self,
        place_id: Optional[str],
        name: Optional[str],
        address: Optional[str],
        lat: Any,
        lng: Any,
        default_id: str,
    ) -> Dict[str, Any]:
        if isinstance(place_id, str) and place_id in PLACES_BY_ID:
            base = PLACES_BY_ID[place_id]
            return {
                "id": base["id"],
                "name": name or base["name"],
                "address": address or base["address"],
                "latitude": safe_float(lat, base["latitude"]),
                "longitude": safe_float(lng, base["longitude"]),
            }
        fallback = PLACES_BY_ID[default_id]
        return {
            "id": place_id or fallback["id"],
            "name": name or fallback["name"],
            "address": address or fallback["address"],
            "latitude": safe_float(lat, fallback["latitude"]),
            "longitude": safe_float(lng, fallback["longitude"]),
        }

    def build_quote(
        self, payload: Dict[str, Any], app_state: Dict[str, Any]
    ) -> Dict[str, Any]:
        pickup = self.resolve_point(
            payload.get("pickupId") or app_state.get("pickupId"),
            payload.get("pickupName") or app_state.get("pickupName"),
            payload.get("pickupAddress") or app_state.get("pickupAddress"),
            payload.get("pickupLat") if "pickupLat" in payload else app_state.get("pickupLat"),
            payload.get("pickupLng") if "pickupLng" in payload else app_state.get("pickupLng"),
            "union_sq",
        )
        dropoff = self.resolve_point(
            payload.get("destinationId") or app_state.get("destinationId"),
            payload.get("destinationName") or app_state.get("destinationName"),
            payload.get("destinationAddress") or app_state.get("destinationAddress"),
            payload.get("destinationLat") if "destinationLat" in payload else app_state.get("destinationLat"),
            payload.get("destinationLng") if "destinationLng" in payload else app_state.get("destinationLng"),
            "sfo_t2",
        )
        selected_tier_id = str(
            payload.get("tierId") or app_state.get("selectedTierId") or "comfort"
        )
        if selected_tier_id not in TIER_BY_ID:
            selected_tier_id = "comfort"

        dist_km = haversine_km(
            pickup["latitude"], pickup["longitude"], dropoff["latitude"], dropoff["longitude"]
        )
        duration_min = max(5, int(round(dist_km * 2.4 + 3)))
        route_coords = interpolate_route(
            pickup["latitude"], pickup["longitude"], dropoff["latitude"], dropoff["longitude"], 6
        )

        tiers: List[Dict[str, Any]] = []
        selected_tier_obj: Optional[Dict[str, Any]] = None
        for cfg in TIER_CONFIG:
            distance_time = round(dist_km * cfg["per_km"] + duration_min * cfg["per_min"], 2)
            total = round(cfg["base_fare"] + distance_time + cfg["service_fee"], 2)
            tier_item = {
                "id": cfg["id"],
                "name": cfg["name"],
                "tagline": cfg["tagline"],
                "icon": cfg["icon"],
                "seats": cfg["seats"],
                "etaMinutes": cfg["eta_min"],
                "etaLabel": f"{cfg['eta_min']} min away",
                "baseFare": cfg["base_fare"],
                "distanceFare": distance_time,
                "serviceFee": cfg["service_fee"],
                "price": total,
                "priceFormatted": format_usd(total),
                "isSelected": cfg["id"] == selected_tier_id,
            }
            tiers.append(tier_item)
            if tier_item["isSelected"]:
                selected_tier_obj = tier_item

        assert selected_tier_obj is not None
        dist_miles = dist_km * 0.621371
        distance_text = f"{dist_miles:.1f} mi ({dist_km:.1f} km)"
        duration_text = f"~{duration_min} min"

        return {
            "aguiResponse": "0.4",
            "state": {
                "isQuoting": False,
                "quoteError": "",
            },
            "appState": {
                "activeStage": "quote_stage",
                "drawerDetent": "medium",
                "pickupId": pickup["id"],
                "pickupName": pickup["name"],
                "pickupAddress": pickup["address"],
                "pickupLat": pickup["latitude"],
                "pickupLng": pickup["longitude"],
                "destinationId": dropoff["id"],
                "destinationName": dropoff["name"],
                "destinationAddress": dropoff["address"],
                "destinationLat": dropoff["latitude"],
                "destinationLng": dropoff["longitude"],
                "distanceText": distance_text,
                "durationText": duration_text,
                "quoteTiers": tiers,
                "selectedTierId": selected_tier_obj["id"],
                "selectedTierName": selected_tier_obj["name"],
                "selectedTierPrice": selected_tier_obj["priceFormatted"],
                "mapMarkers": [make_pickup_marker(pickup), make_dropoff_marker(dropoff)],
                "mapPolylines": [
                    {
                        "id": "quote-route",
                        "coordinates": route_coords,
                        "color": "#111827",
                        "lineWidth": 4,
                    }
                ],
            },
        }

    def book_ride(
        self,
        payload: Dict[str, Any],
        app_state: Dict[str, Any],
        base_url: str,
        idempotency_key: Optional[str],
    ) -> Dict[str, Any]:
        with self._lock:
            if idempotency_key:
                cache_key = f"book:{idempotency_key}"
                if cache_key in self.idempotency:
                    return copy.deepcopy(self.idempotency[cache_key])

            pickup = self.resolve_point(
                payload.get("pickupId") or app_state.get("pickupId"),
                payload.get("pickupName") or app_state.get("pickupName"),
                payload.get("pickupAddress") or app_state.get("pickupAddress"),
                payload.get("pickupLat") if "pickupLat" in payload else app_state.get("pickupLat"),
                payload.get("pickupLng") if "pickupLng" in payload else app_state.get("pickupLng"),
                "union_sq",
            )
            dropoff = self.resolve_point(
                payload.get("destinationId") or app_state.get("destinationId"),
                payload.get("destinationName") or app_state.get("destinationName"),
                payload.get("destinationAddress") or app_state.get("destinationAddress"),
                payload.get("destinationLat") if "destinationLat" in payload else app_state.get("destinationLat"),
                payload.get("destinationLng") if "destinationLng" in payload else app_state.get("destinationLng"),
                "sfo_t2",
            )
            tier_id = str(payload.get("tierId") or app_state.get("selectedTierId") or "comfort")
            tier_cfg = TIER_BY_ID.get(tier_id, TIER_BY_ID["comfort"])
            driver = tier_cfg["driver"]

            dist_km = haversine_km(
                pickup["latitude"], pickup["longitude"], dropoff["latitude"], dropoff["longitude"]
            )
            duration_min = max(5, int(round(dist_km * 2.4 + 3)))
            distance_fare = round(
                dist_km * tier_cfg["per_km"] + duration_min * tier_cfg["per_min"], 2
            )
            fare_subtotal = round(
                tier_cfg["base_fare"] + distance_fare + tier_cfg["service_fee"], 2
            )
            dist_miles = dist_km * 0.621371

            # Driver starts ~0.9 km northwest of pickup and drives in 4 approach steps -> pickup -> dropoff
            start_lat = round(pickup["latitude"] + 0.0068, 6)
            start_lng = round(pickup["longitude"] - 0.0074, 6)
            approach_coords = interpolate_route(
                start_lat, start_lng, pickup["latitude"], pickup["longitude"], 3
            )
            trip_coords = interpolate_route(
                pickup["latitude"], pickup["longitude"], dropoff["latitude"], dropoff["longitude"], 4
            )
            midpoint = trip_coords[2]

            # 6 poll milestones: assigned -> en_route -> arriving -> arrived -> in_trip -> completed
            waypoints = [
                {
                    "status": "assigned",
                    "title": f"{driver['name']} accepted",
                    "subtitle": f"{driver['vehicle']} • Heading toward {pickup['name']}",
                    "lat": approach_coords[0]["latitude"],
                    "lng": approach_coords[0]["longitude"],
                    "next_lat": approach_coords[1]["latitude"],
                    "next_lng": approach_coords[1]["longitude"],
                    "eta_min": tier_cfg["eta_min"],
                    "eta_text": f"{tier_cfg['eta_min']} min",
                    "progress": 0.16,
                    "interval": 3,
                },
                {
                    "status": "en_route",
                    "title": "Driver en route",
                    "subtitle": f"{driver['name']} is on the way to {pickup['name']}",
                    "lat": approach_coords[1]["latitude"],
                    "lng": approach_coords[1]["longitude"],
                    "next_lat": approach_coords[2]["latitude"],
                    "next_lng": approach_coords[2]["longitude"],
                    "eta_min": max(2, tier_cfg["eta_min"] - 2),
                    "eta_text": f"{max(2, tier_cfg['eta_min'] - 2)} min",
                    "progress": 0.34,
                    "interval": 3,
                },
                {
                    "status": "arriving",
                    "title": "Driver arriving soon",
                    "subtitle": f"Look for {driver['vehicle']} ({driver['plate']})",
                    "lat": approach_coords[2]["latitude"],
                    "lng": approach_coords[2]["longitude"],
                    "next_lat": pickup["latitude"],
                    "next_lng": pickup["longitude"],
                    "eta_min": 1,
                    "eta_text": "1 min",
                    "progress": 0.50,
                    "interval": 1.5,
                },
                {
                    "status": "arrived",
                    "title": "Driver has arrived",
                    "subtitle": f"{driver['name']} is waiting at {pickup['name']}",
                    "lat": pickup["latitude"],
                    "lng": pickup["longitude"],
                    "next_lat": midpoint["latitude"],
                    "next_lng": midpoint["longitude"],
                    "eta_min": 0,
                    "eta_text": "Here",
                    "progress": 0.65,
                    "interval": 2,
                },
                {
                    "status": "in_trip",
                    "title": f"Heading to {dropoff['name']}",
                    "subtitle": f"Estimated arrival in {max(2, duration_min // 2)} min",
                    "lat": midpoint["latitude"],
                    "lng": midpoint["longitude"],
                    "next_lat": dropoff["latitude"],
                    "next_lng": dropoff["longitude"],
                    "eta_min": max(2, duration_min // 2),
                    "eta_text": f"{max(2, duration_min // 2)} min",
                    "progress": 0.84,
                    "interval": 2,
                },
                {
                    "status": "completed",
                    "title": "You've arrived!",
                    "subtitle": f"Dropped off at {dropoff['name']}",
                    "lat": dropoff["latitude"],
                    "lng": dropoff["longitude"],
                    "next_lat": dropoff["latitude"],
                    "next_lng": dropoff["longitude"],
                    "eta_min": 0,
                    "eta_text": "Arrived",
                    "progress": 1.0,
                    "interval": None,
                },
            ]

            ride_id = f"ride_{uuid.uuid4().hex[:8]}"
            initial_heading = bearing_degrees(
                start_lat, start_lng, pickup["latitude"], pickup["longitude"]
            )
            payment_method = str(
                payload.get("paymentMethod") or app_state.get("paymentMethod") or "Apple Pay"
            )
            rider_name = str(payload.get("riderName") or app_state.get("riderName") or "Alex")

            ride_record: Dict[str, Any] = {
                "rideId": ride_id,
                "riderName": rider_name,
                "paymentMethod": payment_method,
                "pickup": pickup,
                "dropoff": dropoff,
                "tierId": tier_cfg["id"],
                "tierName": tier_cfg["name"],
                "driver": driver,
                "distanceText": f"{dist_miles:.1f} mi ({dist_km:.1f} km)",
                "durationText": f"{duration_min} min",
                "baseFare": tier_cfg["base_fare"],
                "distanceFare": distance_fare,
                "serviceFee": tier_cfg["service_fee"],
                "fareSubtotal": fare_subtotal,
                "tipAmount": 0.0,
                "totalPaid": fare_subtotal,
                "rating": None,
                "status": "confirmed",
                "stepIndex": -1,
                "waypoints": waypoints,
                "approachCoords": approach_coords,
                "tripCoords": trip_coords,
                "createdAt": datetime.now(timezone.utc).strftime("%Y-%m-%d %H:%M UTC"),
                "completedAt": "",
            }
            self.rides[ride_id] = ride_record

            markers = [
                make_pickup_marker(pickup),
                make_dropoff_marker(dropoff),
                make_driver_marker(
                    driver["name"], driver["plate"], start_lat, start_lng, initial_heading
                ),
            ]
            polylines = [
                {
                    "id": "driver-approach",
                    "coordinates": approach_coords,
                    "color": "#2563EB",
                    "lineWidth": 3,
                    "dashed": True,
                },
                {
                    "id": "trip-route",
                    "coordinates": trip_coords,
                    "color": "#111827",
                    "lineWidth": 4,
                },
            ]

            response: Dict[str, Any] = {
                "aguiResponse": "0.4",
                "state": {
                    "isBooking": False,
                    "bookingError": "",
                    "rideId": ride_id,
                    "rideStatus": "confirmed",
                },
                "appState": {
                    "activeStage": "tracking_stage",
                    "drawerDetent": "medium",
                    "activeRideId": ride_id,
                    "lastReceiptRideId": ride_id,
                    "rideStatus": "confirmed",
                    "rideStatusTitle": "Ride confirmed",
                    "rideStatusSubtitle": f"Matching {driver['name']} ({driver['vehicle']})",
                    "rideProgress": 0.08,
                    "rideCompleted": False,
                    "etaMinutes": tier_cfg["eta_min"],
                    "etaText": f"{tier_cfg['eta_min']} min",
                    "driverName": driver["name"],
                    "driverRating": driver["rating"],
                    "vehicleModel": driver["vehicle"],
                    "vehiclePlate": driver["plate"],
                    "fareTotal": format_usd(fare_subtotal),
                    "mapMarkers": markers,
                    "mapPolylines": polylines,
                },
                "refresh": {
                    "interval": 3,
                    "endpoint": f"{base_url}/callbacks/ride-status",
                    "method": "POST",
                    "event": "ride.poll",
                    "includeAppState": ["activeRideId"],
                    "stopWhen": "$app.rideCompleted",
                    "onlyWhileActive": True,
                },
                "actions": [
                    {
                        "type": "toast",
                        "message": f"{driver['name']} assigned • {driver['vehicle']} ({driver['plate']})",
                        "style": "success",
                        "duration": 2.5,
                    }
                ],
                "prefetch": [
                    {
                        "id": "trip-receipt",
                        "kind": "screen",
                        "url": f"{base_url}/blocks/trip-receipt.json",
                        "version": "1",
                        "priority": "high",
                    }
                ],
            }

            if idempotency_key:
                self.idempotency[f"book:{idempotency_key}"] = copy.deepcopy(response)
            return response

    def poll_ride_status(
        self, payload: Dict[str, Any], app_state: Dict[str, Any], base_url: str
    ) -> Optional[Dict[str, Any]]:
        with self._lock:
            ride_id = str(payload.get("rideId") or app_state.get("activeRideId") or "")
            ride = self.rides.get(ride_id)
            if not ride:
                return None

            if ride["status"] == "cancelled":
                return {
                    "aguiResponse": "0.4",
                    "state": {"rideStatus": "cancelled"},
                    "appState": {"activeStage": "home_stage", "rideStatus": "cancelled"},
                    "refresh": None,
                }

            waypoints = ride["waypoints"]
            next_idx = min(ride["stepIndex"] + 1, len(waypoints) - 1)
            ride["stepIndex"] = next_idx
            wp = waypoints[next_idx]
            ride["status"] = wp["status"]

            driver = ride["driver"]
            pickup = ride["pickup"]
            dropoff = ride["dropoff"]
            heading = bearing_degrees(wp["lat"], wp["lng"], wp["next_lat"], wp["next_lng"])

            if wp["status"] == "completed":
                ride["completedAt"] = datetime.now(timezone.utc).strftime("%Y-%m-%d %H:%M UTC")
                markers = [make_pickup_marker(pickup), make_dropoff_marker(dropoff)]
                polylines = [
                    {
                        "id": "completed-route",
                        "coordinates": ride["tripCoords"],
                        "color": "#16A34A",
                        "lineWidth": 4,
                    }
                ]
                return {
                    "aguiResponse": "0.4",
                    "state": {
                        "rideId": ride_id,
                        "rideStatus": "completed",
                        "etaMinutes": 0,
                        "progress": 1.0,
                        "driverLat": wp["lat"],
                        "driverLng": wp["lng"],
                        "driverHeading": heading,
                    },
                    "appState": {
                        "activeStage": "completed_stage",
                        "drawerDetent": "medium",
                        "activeRideId": ride_id,
                        "lastReceiptRideId": ride_id,
                        "rideStatus": "completed",
                        "rideStatusTitle": wp["title"],
                        "rideStatusSubtitle": wp["subtitle"],
                        "rideProgress": 1.0,
                        "rideCompleted": True,
                        "etaMinutes": 0,
                        "etaText": "Arrived",
                        "mapMarkers": markers,
                        "mapPolylines": polylines,
                    },
                    "refresh": None,
                    "actions": [
                        {
                            "type": "toast",
                            "message": f"Arrived at {dropoff['name']}! Rate your trip.",
                            "style": "success",
                            "duration": 3.0,
                        }
                    ],
                }

            markers = [
                make_pickup_marker(pickup),
                make_dropoff_marker(dropoff),
                make_driver_marker(driver["name"], driver["plate"], wp["lat"], wp["lng"], heading),
            ]
            if wp["status"] in ("assigned", "en_route", "arriving"):
                polylines = [
                    {
                        "id": "driver-approach",
                        "coordinates": [
                            {"latitude": wp["lat"], "longitude": wp["lng"]},
                            {"latitude": pickup["latitude"], "longitude": pickup["longitude"]},
                        ],
                        "color": "#2563EB",
                        "lineWidth": 3,
                        "dashed": True,
                    },
                    {
                        "id": "trip-route",
                        "coordinates": ride["tripCoords"],
                        "color": "#111827",
                        "lineWidth": 4,
                    },
                ]
            else:
                polylines = [
                    {
                        "id": "trip-route",
                        "coordinates": [
                            {"latitude": wp["lat"], "longitude": wp["lng"]},
                            {"latitude": dropoff["latitude"], "longitude": dropoff["longitude"]},
                        ],
                        "color": "#111827",
                        "lineWidth": 4,
                    }
                ]

            resp: Dict[str, Any] = {
                "aguiResponse": "0.4",
                "state": {
                    "rideId": ride_id,
                    "rideStatus": wp["status"],
                    "etaMinutes": wp["eta_min"],
                    "progress": wp["progress"],
                    "driverLat": wp["lat"],
                    "driverLng": wp["lng"],
                    "driverHeading": heading,
                },
                "appState": {
                    "activeRideId": ride_id,
                    "rideStatus": wp["status"],
                    "rideStatusTitle": wp["title"],
                    "rideStatusSubtitle": wp["subtitle"],
                    "rideProgress": wp["progress"],
                    "rideCompleted": False,
                    "etaMinutes": wp["eta_min"],
                    "etaText": wp["eta_text"],
                    "mapMarkers": markers,
                    "mapPolylines": polylines,
                },
                "refresh": {
                    "interval": wp["interval"],
                    "endpoint": f"{base_url}/callbacks/ride-status",
                    "method": "POST",
                    "event": "ride.poll",
                    "includeAppState": ["activeRideId"],
                    "stopWhen": "$app.rideCompleted",
                    "onlyWhileActive": True,
                },
            }
            if wp["status"] == "arrived":
                resp["actions"] = [
                    {
                        "type": "toast",
                        "message": f"{driver['name']} has arrived at {pickup['name']}!",
                        "style": "info",
                        "duration": 2.5,
                    }
                ]
            return resp

    def rate_ride(self, payload: Dict[str, Any], app_state: Dict[str, Any]) -> Optional[Dict[str, Any]]:
        with self._lock:
            ride_id = str(
                payload.get("rideId")
                or app_state.get("activeRideId")
                or app_state.get("lastReceiptRideId")
                or ""
            )
            ride = self.rides.get(ride_id)
            if not ride:
                return None

            rating = max(1, min(5, int(safe_float(payload.get("rating"), 5))))
            tip = max(0.0, round(safe_float(payload.get("tip"), 0.0), 2))
            ride["rating"] = rating
            ride["tipAmount"] = tip
            ride["totalPaid"] = round(ride["fareSubtotal"] + tip, 2)

            history_entry = {
                "rideId": ride_id,
                "destination": ride["dropoff"]["name"],
                "totalPaid": format_usd(ride["totalPaid"]),
                "rating": rating,
                "tip": format_usd(tip),
                "completedAt": ride["completedAt"] or ride["createdAt"],
            }
            self.trip_history = [h for h in self.trip_history if h["rideId"] != ride_id]
            self.trip_history.insert(0, history_entry)
            self.trip_history = self.trip_history[:10]

            pickup = ride["pickup"]
            tip_msg = f" + {format_usd(tip)} tip" if tip > 0 else ""
            return {
                "aguiResponse": "0.4",
                "state": {
                    "isSubmittingRating": False,
                    "ratedRideId": ride_id,
                    "savedRating": rating,
                    "savedTip": tip,
                },
                "appState": {
                    "activeStage": "home_stage",
                    "drawerDetent": "medium",
                    "activeRideId": "",
                    "lastReceiptRideId": ride_id,
                    "rideStatus": "idle",
                    "rideStatusTitle": "Ready to ride",
                    "rideStatusSubtitle": "",
                    "rideProgress": 0.0,
                    "rideCompleted": False,
                    "hasHistory": True,
                    "tripHistory": copy.deepcopy(self.trip_history),
                    "mapMarkers": [make_pickup_marker(pickup)],
                    "mapPolylines": [],
                },
                "refresh": None,
                "actions": [
                    {
                        "type": "toast",
                        "message": f"Thanks for rating {rating}★{tip_msg}!",
                        "style": "success",
                        "duration": 2.8,
                    }
                ],
            }

    def cancel_ride(self, payload: Dict[str, Any], app_state: Dict[str, Any]) -> Optional[Dict[str, Any]]:
        with self._lock:
            ride_id = str(payload.get("rideId") or app_state.get("activeRideId") or "")
            ride = self.rides.get(ride_id)
            if not ride:
                return None

            ride["status"] = "cancelled"
            pickup = ride["pickup"]
            return {
                "aguiResponse": "0.4",
                "state": {
                    "isCancelling": False,
                    "cancelledRideId": ride_id,
                    "rideStatus": "cancelled",
                },
                "appState": {
                    "activeStage": "home_stage",
                    "drawerDetent": "medium",
                    "activeRideId": "",
                    "rideStatus": "idle",
                    "rideStatusTitle": "Ready to ride",
                    "rideStatusSubtitle": "",
                    "rideProgress": 0.0,
                    "rideCompleted": False,
                    "mapMarkers": [make_pickup_marker(pickup)],
                    "mapPolylines": [],
                },
                "refresh": None,
                "actions": [
                    {
                        "type": "toast",
                        "message": "Ride cancelled — no cancellation fee charged.",
                        "style": "warning",
                        "duration": 2.5,
                    }
                ],
            }

    def get_receipt_state(self, ride_id: str) -> Optional[Dict[str, Any]]:
        with self._lock:
            ride = self.rides.get(ride_id)
            if not ride:
                return None
            rating_summary = (
                f"Rated {ride['rating']}★" if ride["rating"] is not None else "Pending rating"
            )
            return {
                "rideId": ride["rideId"],
                "completedAt": ride["completedAt"] or ride["createdAt"],
                "pickupName": ride["pickup"]["name"],
                "pickupAddress": ride["pickup"]["address"],
                "destinationName": ride["dropoff"]["name"],
                "destinationAddress": ride["dropoff"]["address"],
                "tierName": ride["tierName"],
                "distanceText": ride["distanceText"],
                "durationText": ride["durationText"],
                "driverName": ride["driver"]["name"],
                "driverRating": ride["driver"]["rating"],
                "vehicleModel": ride["driver"]["vehicle"],
                "vehiclePlate": ride["driver"]["plate"],
                "baseFare": format_usd(ride["baseFare"]),
                "distanceFare": format_usd(ride["distanceFare"]),
                "serviceFee": format_usd(ride["serviceFee"]),
                "tipAmount": format_usd(ride["tipAmount"]),
                "totalPaid": format_usd(ride["totalPaid"]),
                "paymentMethod": ride["paymentMethod"],
                "ratingSummary": rating_summary,
            }


def build_receipt_navigation_action(base_url: str) -> Dict[str, Any]:
    """Zero-wait remotePayload navigation with cacheBlockId + $input-hydrated skeleton shell."""
    return {
        "type": "navigate",
        "presentation": "modal",
        "data": {
            "fromState": {
                "destinationName": "$app.destinationName",
                "pickupName": "$app.pickupName",
                "fareTotal": "$app.fareTotal",
                "driverName": "$app.driverName",
                "vehicleModel": "$app.vehicleModel",
            }
        },
        "destination": {
            "type": "remotePayload",
            "url": f"{base_url}/trips/{{{{$app.lastReceiptRideId}}}}",
            "cacheBlockId": "trip-receipt",
            "title": "Trip Receipt",
            "shell": {
                "type": "vstack",
                "alignment": "leading",
                "spacing": 14,
                "inlineStyle": {"padding": 16},
                "children": [
                    {
                        "type": "text",
                        "text": "Trip to {{$input.destinationName}}",
                        "style": "stageTitle",
                    },
                    {
                        "type": "text",
                        "text": "{{$input.pickupName}} • {{$input.fareTotal}}",
                        "style": "bodyMuted",
                    },
                    {
                        "type": "text",
                        "text": "Driver: {{$input.driverName}} ({{$input.vehicleModel}})",
                        "style": "rowSubtitle",
                    },
                    {
                        "type": "skeleton",
                        "shape": "roundedRectangle",
                        "height": 110,
                        "cornerRadius": 16,
                    },
                    {
                        "type": "skeleton",
                        "shape": "roundedRectangle",
                        "height": 150,
                        "cornerRadius": 16,
                    },
                    {
                        "type": "skeleton",
                        "shape": "text",
                        "lines": 2,
                        "lineSpacing": 8,
                    },
                ],
            },
        },
    }


def make_pickup_chip(place_id: str, label: str) -> Dict[str, Any]:
    place = PLACES_BY_ID[place_id]
    return {
        "type": "text",
        "text": label,
        "style": "chip",
        "onTap": [
            {"type": "setAppState", "key": "pickupId", "value": place["id"]},
            {"type": "setAppState", "key": "pickupName", "value": place["name"]},
            {"type": "setAppState", "key": "pickupAddress", "value": place["address"]},
            {"type": "setAppState", "key": "pickupLat", "value": place["latitude"]},
            {"type": "setAppState", "key": "pickupLng", "value": place["longitude"]},
            {
                "type": "setAppState",
                "key": "mapMarkers",
                "value": [make_pickup_marker(place)],
            },
            {
                "type": "invokeAction",
                "name": "notifyInfo",
                "data": {"static": {"text": f"Pickup set to {place['name']}"}},
            },
        ],
    }


def build_boot_document(base_url: str) -> Dict[str, Any]:
    parsed = urlparse(base_url)
    host_only = parsed.hostname or "127.0.0.1"
    default_pickup = PLACES_BY_ID["union_sq"]
    initial_places = [
        {
            "id": p["id"],
            "name": p["name"],
            "address": p["address"],
            "category": p["category"],
            "icon": p["icon"],
            "latitude": p["latitude"],
            "longitude": p["longitude"],
        }
        for p in PLACES[:6]
        if p["id"] != "union_sq"
    ]

    gps_apply_script = (
        "const loc = state.$location; "
        "if (!loc || !loc.authorized || loc.latitude == null) return {}; "
        "return { appState: { pickupId: 'gps_current', pickupName: 'Current Location', "
        "pickupAddress: 'GPS Fix', pickupLat: loc.latitude, pickupLng: loc.longitude, "
        "mapMarkers: [{ id: 'pickup', title: 'Current Location', subtitle: 'Pickup', "
        "latitude: loc.latitude, longitude: loc.longitude, systemImage: 'figure.wave', "
        "tint: '#16A34A', style: 'pill' }] } };"
    )

    tier_select_script = (
        "const item = inputs.$item; if (!item) return {}; "
        "const tiers = (state.$app.quoteTiers || []).map(t => Object.assign({}, t, { isSelected: t.id === item.id })); "
        "return { appState: { selectedTierId: item.id, selectedTierName: item.name, "
        "selectedTierPrice: item.priceFormatted, quoteTiers: tiers } };"
    )

    return {
        "schemaVersion": "0.4",
        "id": APP_ID,
        "title": "CityCab",
        "description": "Native-first ride hailing powered by AGUI v0.4 and Cloud Run",
        "icon": "car.fill",
        "navigationBarDisplayMode": "hidden",
        "networkDomains": [host_only],
        "permissions": [
            {
                "type": "locationWhenInUse",
                "purpose": "Show your live position on the map and set nearby pickup locations.",
            }
        ],
        "imports": [
            {
                "id": "taxi-theme",
                "kind": "styles",
                "url": f"{base_url}/blocks/taxi-theme.json",
                "version": "1",
            },
            {
                "id": "taxi-macros",
                "kind": "actions",
                "url": f"{base_url}/blocks/taxi-macros.json",
                "version": "1",
            },
            {
                "id": "driver-badge",
                "kind": "node",
                "url": f"{base_url}/blocks/driver-badge.json",
                "version": "1",
            },
        ],
        "prefetch": [
            {
                "id": "trip-receipt",
                "kind": "screen",
                "url": f"{base_url}/blocks/trip-receipt.json",
                "version": "1",
                "priority": "normal",
            }
        ],
        "persistedAppStateKeys": ["riderName", "paymentMethod", "tripHistory", "lastReceiptRideId"],
        "appState": {
            "activeStage": "home_stage",
            "drawerDetent": "medium",
            "riderName": "Alex",
            "paymentMethod": "Apple Pay",
            "pickupId": default_pickup["id"],
            "pickupName": default_pickup["name"],
            "pickupAddress": default_pickup["address"],
            "pickupLat": default_pickup["latitude"],
            "pickupLng": default_pickup["longitude"],
            "destinationId": "",
            "destinationName": "",
            "destinationAddress": "",
            "destinationLat": default_pickup["latitude"],
            "destinationLng": default_pickup["longitude"],
            "distanceText": "",
            "durationText": "",
            "quoteTiers": [],
            "selectedTierId": "comfort",
            "selectedTierName": "CityComfort",
            "selectedTierPrice": "$0.00",
            "activeRideId": "",
            "lastReceiptRideId": "",
            "rideStatus": "idle",
            "rideStatusTitle": "Ready to ride",
            "rideStatusSubtitle": "",
            "rideProgress": 0.0,
            "rideCompleted": False,
            "etaMinutes": 0,
            "etaText": "",
            "driverName": "",
            "driverRating": "4.9",
            "vehicleModel": "",
            "vehiclePlate": "",
            "fareTotal": "$0.00",
            "hasHistory": False,
            "tripHistory": [],
            "mapMarkers": [make_pickup_marker(default_pickup)],
            "mapPolylines": [],
        },
        "root": {
            "type": "drawer",
            "detents": ["small", "medium", "large"],
            "detentBind": "$app.drawerDetent",
            "dragIndicator": True,
            "interactiveBackground": True,
            "cornerRadius": 24,
            "backgroundColor": "systemBackground",
            "background": {
                "type": "zstack",
                "alignment": "topLeading",
                "children": [
                    {
                        "type": "map",
                        "latitude": default_pickup["latitude"],
                        "longitude": default_pickup["longitude"],
                        "latitudeDelta": 0.04,
                        "longitudeDelta": 0.04,
                        "markersBind": "$app.mapMarkers",
                        "polylinesBind": "$app.mapPolylines",
                        "cameraMode": "fitMarkers",
                        "showsUserLocation": True,
                        "showsUserLocationButton": True,
                        "showsCompass": True,
                        "inlineStyle": {"ignoresSafeArea": True},
                    },
                    {
                        "type": "hstack",
                        "spacing": 8,
                        "alignment": "center",
                        "style": "floatingPill",
                        "inlineStyle": {
                            "padding": {"top": 8, "leading": 12, "bottom": 8, "trailing": 14}
                        },
                        "children": [
                            {
                                "type": "image",
                                "systemName": "car.fill",
                                "inlineStyle": {"foregroundColor": "#111827"},
                            },
                            {
                                "type": "text",
                                "text": "CityCab",
                                "style": "brandTitle",
                            },
                            {
                                "type": "text",
                                "text": "• {{$app.rideStatusTitle}}",
                                "style": "rowSubtitle",
                                "lineLimit": 1,
                            },
                        ],
                    },
                ],
            },
            "children": [
                {
                    "type": "screenSlot",
                    "id": "drawer_stage",
                    "screenIdBind": "$app.activeStage",
                    "inlineStyle": {"maxHeight": "infinity"},
                }
            ],
        },
        "screens": {
            "home_stage": {
                "title": "Where to?",
                "state": {
                    "searchQuery": "",
                    "isSearching": False,
                    "isQuoting": False,
                    "quoteError": "",
                    "locationStatus": "",
                    "placesCache": initial_places,
                },
                "root": {
                    "type": "vstack",
                    "alignment": "leading",
                    "spacing": 10,
                    "inlineStyle": {
                        "padding": {"top": 4, "leading": 16, "bottom": 8, "trailing": 16},
                        "maxHeight": "infinity",
                    },
                    "children": [
                        {
                            "type": "hstack",
                            "alignment": "center",
                            "children": [
                                {
                                    "type": "vstack",
                                    "alignment": "leading",
                                    "spacing": 2,
                                    "children": [
                                        {
                                            "type": "text",
                                            "text": "Where to, {{$app.riderName}}?",
                                            "style": "stageTitle",
                                        },
                                        {
                                            "type": "text",
                                            "text": "Pickup: {{$app.pickupName}}",
                                            "style": "rowSubtitle",
                                        },
                                    ],
                                },
                                {"type": "spacer"},
                                {
                                    "type": "button",
                                    "label": "Use GPS",
                                    "systemImage": "location.fill",
                                    "inlineStyle": {"buttonStyle": "bordered"},
                                    "action": {
                                        "type": "requestPermission",
                                        "permission": "locationWhenInUse",
                                        "statusKey": "locationStatus",
                                        "onGranted": [
                                            {"type": "startLocationUpdates"},
                                            {
                                                "type": "fetchCurrentLocation",
                                                "onSuccess": [
                                                    {
                                                        "type": "javascript",
                                                        "id": "apply-gps-pickup",
                                                        "script": gps_apply_script,
                                                    },
                                                    {
                                                        "type": "invokeAction",
                                                        "name": "notifySuccess",
                                                        "data": {
                                                            "static": {
                                                                "text": "Using your current GPS location"
                                                            }
                                                        },
                                                    },
                                                ],
                                            },
                                        ],
                                        "onDenied": [
                                            {
                                                "type": "invokeAction",
                                                "name": "notifyInfo",
                                                "data": {
                                                    "static": {
                                                        "text": "Location off — pick a curated pickup spot below"
                                                    }
                                                },
                                            }
                                        ],
                                    },
                                },
                            ],
                        },
                        {
                            "type": "scroll",
                            "axis": "horizontal",
                            "showsIndicators": False,
                            "children": [
                                {
                                    "type": "hstack",
                                    "spacing": 8,
                                    "children": [
                                        make_pickup_chip("union_sq", "Union Square"),
                                        make_pickup_chip("ferry_bldg", "Ferry Building"),
                                        make_pickup_chip("caltrain", "Caltrain 4th & King"),
                                    ],
                                }
                            ],
                        },
                        {
                            "type": "hstack",
                            "spacing": 8,
                            "alignment": "center",
                            "style": "searchBar",
                            "children": [
                                {
                                    "type": "image",
                                    "systemName": "magnifyingglass",
                                    "inlineStyle": {"foregroundColor": "secondary"},
                                },
                                {
                                    "type": "textField",
                                    "bind": "searchQuery",
                                    "placeholder": "Search SFO, Chase Center, landmarks...",
                                    "textFieldStyle": "plain",
                                    "clearButton": True,
                                    "submitLabel": "search",
                                },
                            ],
                        },
                        {
                            "type": "progressView",
                            "progressStyle": "linear",
                            "visibleWhen": "isQuoting",
                            "tint": "#111827",
                        },
                        {
                            "type": "hstack",
                            "spacing": 10,
                            "alignment": "center",
                            "style": "card",
                            "visibleWhen": "$app.hasHistory",
                            "onTap": build_receipt_navigation_action(base_url),
                            "children": [
                                {
                                    "type": "image",
                                    "systemName": "doc.text.fill",
                                    "inlineStyle": {"foregroundColor": "#111827"},
                                },
                                {
                                    "type": "text",
                                    "text": "View last trip receipt",
                                    "style": "rowTitle",
                                },
                                {"type": "spacer"},
                                {
                                    "type": "image",
                                    "systemName": "chevron.right",
                                    "inlineStyle": {"foregroundColor": "secondary"},
                                },
                            ],
                        },
                        {
                            "type": "list",
                            "itemIdKey": "id",
                            "listStyle": "plain",
                            "rowSeparator": "hidden",
                            "rowInsets": {"top": 4, "leading": 0, "bottom": 4, "trailing": 0},
                            "rowBackground": "clear",
                            "inlineStyle": {"maxHeight": "infinity"},
                            "dataSource": {
                                "cacheKey": "placesCache",
                                "idKey": "id",
                                "queryBind": "searchQuery",
                                "filterFields": ["name", "address", "category"],
                                "showAllWhenEmpty": True,
                                "remote": {
                                    "url": f"{base_url}/api/places/search",
                                    "method": "GET",
                                    "queryParam": "q",
                                    "debounceMs": 200,
                                    "minQueryLength": 1,
                                    "resultsPath": "items",
                                    "mergeStrategy": "upsert",
                                    "loadingKey": "isSearching",
                                },
                            },
                            "onItemTap": {
                                "type": "callback",
                                "id": "get-quote",
                                "event": "ride.quote",
                                "endpoint": f"{base_url}/callbacks/quote",
                                "method": "POST",
                                "data": {
                                    "fromState": {
                                        "destinationId": "$item.id",
                                        "destinationName": "$item.name",
                                        "destinationAddress": "$item.address",
                                        "destinationLat": "$item.latitude",
                                        "destinationLng": "$item.longitude",
                                    }
                                },
                                "includeAppState": [
                                    "pickupId",
                                    "pickupName",
                                    "pickupAddress",
                                    "pickupLat",
                                    "pickupLng",
                                    "selectedTierId",
                                ],
                                "loadingKey": "isQuoting",
                                "errorKey": "quoteError",
                                "cancelPrevious": True,
                                "onError": [
                                    {
                                        "type": "toast",
                                        "message": "Unable to calculate fare quote.",
                                        "style": "error",
                                    }
                                ],
                            },
                            "emptyState": {
                                "type": "vstack",
                                "spacing": 6,
                                "inlineStyle": {"padding": 20},
                                "children": [
                                    {
                                        "type": "text",
                                        "text": "No matching places",
                                        "style": "rowTitle",
                                    },
                                    {
                                        "type": "text",
                                        "text": "Try searching for Airport, Wharf, or Park.",
                                        "style": "rowSubtitle",
                                    },
                                ],
                            },
                            "itemTemplate": {
                                "type": "hstack",
                                "spacing": 12,
                                "alignment": "center",
                                "style": "card",
                                "children": [
                                    {
                                        "type": "zstack",
                                        "style": "iconTile",
                                        "children": [
                                            {
                                                "type": "image",
                                                "systemName": "{{$item.icon}}",
                                                "inlineStyle": {"foregroundColor": "#111827"},
                                            }
                                        ],
                                    },
                                    {
                                        "type": "vstack",
                                        "alignment": "leading",
                                        "spacing": 2,
                                        "children": [
                                            {
                                                "type": "text",
                                                "text": "{{$item.name}}",
                                                "style": "rowTitle",
                                                "lineLimit": 1,
                                            },
                                            {
                                                "type": "text",
                                                "text": "{{$item.address}}",
                                                "style": "rowSubtitle",
                                                "lineLimit": 1,
                                            },
                                        ],
                                    },
                                    {"type": "spacer"},
                                    {
                                        "type": "text",
                                        "text": "{{$item.category}}",
                                        "style": "categoryBadge",
                                    },
                                ],
                            },
                        },
                    ],
                },
            },
            "quote_stage": {
                "title": "Choose a Ride",
                "state": {
                    "isBooking": False,
                    "bookingError": "",
                },
                "root": {
                    "type": "vstack",
                    "alignment": "leading",
                    "spacing": 10,
                    "inlineStyle": {
                        "padding": {"top": 4, "leading": 16, "bottom": 12, "trailing": 16},
                        "maxHeight": "infinity",
                    },
                    "children": [
                        {
                            "type": "hstack",
                            "alignment": "center",
                            "spacing": 10,
                            "children": [
                                {
                                    "type": "button",
                                    "label": "Back",
                                    "systemImage": "chevron.left",
                                    "inlineStyle": {"buttonStyle": "bordered"},
                                    "action": {
                                        "type": "invokeAction",
                                        "name": "resetToHome",
                                        "data": {
                                            "static": {"message": "Choose a new destination"}
                                        },
                                    },
                                },
                                {
                                    "type": "vstack",
                                    "alignment": "leading",
                                    "spacing": 2,
                                    "children": [
                                        {
                                            "type": "text",
                                            "text": "{{$app.destinationName}}",
                                            "style": "rowTitle",
                                            "lineLimit": 1,
                                        },
                                        {
                                            "type": "text",
                                            "text": "{{$app.pickupName}} • {{$app.distanceText}} • {{$app.durationText}}",
                                            "style": "rowSubtitle",
                                            "lineLimit": 1,
                                        },
                                    ],
                                },
                                {"type": "spacer"},
                            ],
                        },
                        {
                            "type": "list",
                            "itemsBind": "$app.quoteTiers",
                            "itemIdKey": "id",
                            "listStyle": "plain",
                            "rowSeparator": "hidden",
                            "rowInsets": {"top": 4, "leading": 0, "bottom": 4, "trailing": 0},
                            "rowBackground": "clear",
                            "inlineStyle": {"maxHeight": "infinity"},
                            "onItemTap": {
                                "type": "animate",
                                "animation": "snappy",
                                "action": {
                                    "type": "javascript",
                                    "id": "select-tier",
                                    "inputs": ["$item"],
                                    "script": tier_select_script,
                                },
                            },
                            "itemTemplate": {
                                "type": "hstack",
                                "spacing": 12,
                                "alignment": "center",
                                "style": "card",
                                "styleWhen": [
                                    {"condition": "$item.isSelected", "style": "cardSelected"}
                                ],
                                "children": [
                                    {
                                        "type": "zstack",
                                        "style": "iconTile",
                                        "children": [
                                            {
                                                "type": "image",
                                                "systemName": "{{$item.icon}}",
                                                "inlineStyle": {"foregroundColor": "#111827"},
                                            }
                                        ],
                                    },
                                    {
                                        "type": "vstack",
                                        "alignment": "leading",
                                        "spacing": 2,
                                        "children": [
                                            {
                                                "type": "text",
                                                "text": "{{$item.name}}",
                                                "style": "rowTitle",
                                            },
                                            {
                                                "type": "text",
                                                "text": "{{$item.etaLabel}} • {{$item.seats}} seats",
                                                "style": "rowSubtitle",
                                            },
                                            {
                                                "type": "text",
                                                "text": "{{$item.tagline}}",
                                                "style": "captionMuted",
                                                "visibleWhen": "$item.isSelected",
                                            },
                                        ],
                                    },
                                    {"type": "spacer"},
                                    {
                                        "type": "text",
                                        "text": "{{$item.priceFormatted}}",
                                        "style": "priceText",
                                    },
                                ],
                            },
                        },
                        {
                            "type": "hstack",
                            "alignment": "center",
                            "children": [
                                {
                                    "type": "image",
                                    "systemName": "creditcard.fill",
                                    "inlineStyle": {"foregroundColor": "secondary"},
                                },
                                {
                                    "type": "text",
                                    "text": "Payment",
                                    "style": "bodyMuted",
                                },
                                {"type": "spacer"},
                                {
                                    "type": "picker",
                                    "bind": "$app.paymentMethod",
                                    "label": "Payment Method",
                                    "pickerStyle": "menu",
                                    "options": [
                                        "Apple Pay",
                                        "Visa •••• 4242",
                                        "Corporate Card",
                                    ],
                                },
                            ],
                        },
                        {
                            "type": "button",
                            "label": "Confirm {{$app.selectedTierName}} • {{$app.selectedTierPrice}}",
                            "style": "primaryButton",
                            "disabledWhen": "isBooking",
                            "action": {
                                "type": "callback",
                                "id": "book-ride",
                                "event": "ride.book",
                                "endpoint": f"{base_url}/callbacks/book",
                                "method": "POST",
                                "includeAppState": [
                                    "pickupId",
                                    "pickupName",
                                    "pickupAddress",
                                    "pickupLat",
                                    "pickupLng",
                                    "destinationId",
                                    "destinationName",
                                    "destinationAddress",
                                    "destinationLat",
                                    "destinationLng",
                                    "selectedTierId",
                                    "riderName",
                                    "paymentMethod",
                                ],
                                "loadingKey": "isBooking",
                                "errorKey": "bookingError",
                                "cancelPrevious": True,
                                "onError": [
                                    {
                                        "type": "toast",
                                        "message": "Could not confirm booking. Please retry.",
                                        "style": "error",
                                    }
                                ],
                            },
                        },
                    ],
                },
            },
            "tracking_stage": {
                "title": "Live Trip",
                "state": {
                    "isCancelling": False,
                },
                "refresh": {
                    "interval": 3,
                    "endpoint": f"{base_url}/callbacks/ride-status",
                    "method": "POST",
                    "event": "ride.poll",
                    "includeAppState": ["activeRideId"],
                    "stopWhen": "$app.rideCompleted",
                    "onlyWhileActive": True,
                },
                "root": {
                    "type": "scroll",
                    "axis": "vertical",
                    "showsIndicators": False,
                    "children": [
                        {
                            "type": "vstack",
                            "alignment": "leading",
                            "spacing": 12,
                            "inlineStyle": {
                                "padding": {"top": 4, "leading": 16, "bottom": 16, "trailing": 16}
                            },
                            "children": [
                                {
                                    "type": "vstack",
                                    "alignment": "leading",
                                    "spacing": 3,
                                    "children": [
                                        {
                                            "type": "text",
                                            "text": "{{$app.rideStatusTitle}}",
                                            "style": "stageTitle",
                                        },
                                        {
                                            "type": "text",
                                            "text": "{{$app.rideStatusSubtitle}}",
                                            "style": "bodyMuted",
                                        },
                                    ],
                                },
                                {
                                    "type": "progressView",
                                    "valueBind": "$app.rideProgress",
                                    "total": 1.0,
                                    "progressStyle": "linear",
                                    "tint": "#111827",
                                },
                                {
                                    "type": "blockRef",
                                    "ref": "driver-badge",
                                    "props": {
                                        "driverName": "{{$app.driverName}}",
                                        "driverRating": "{{$app.driverRating}}",
                                        "vehicleModel": "{{$app.vehicleModel}}",
                                        "vehiclePlate": "{{$app.vehiclePlate}}",
                                        "etaText": "{{$app.etaText}}",
                                        "statusLabel": "{{$app.selectedTierName}}",
                                    },
                                    "fallback": {
                                        "type": "skeleton",
                                        "shape": "roundedRectangle",
                                        "height": 74,
                                        "cornerRadius": 14,
                                    },
                                },
                                {
                                    "type": "vstack",
                                    "alignment": "leading",
                                    "spacing": 6,
                                    "style": "card",
                                    "children": [
                                        {
                                            "type": "text",
                                            "text": "Pickup: {{$app.pickupName}}",
                                            "style": "rowSubtitle",
                                        },
                                        {
                                            "type": "text",
                                            "text": "Dropoff: {{$app.destinationName}}",
                                            "style": "rowTitle",
                                        },
                                        {
                                            "type": "text",
                                            "text": "Estimated fare: {{$app.fareTotal}} • {{$app.paymentMethod}}",
                                            "style": "captionMuted",
                                        },
                                    ],
                                },
                                {
                                    "type": "hstack",
                                    "spacing": 10,
                                    "children": [
                                        {
                                            "type": "button",
                                            "label": "Update Status",
                                            "systemImage": "arrow.clockwise",
                                            "style": "secondaryButton",
                                            "action": {
                                                "type": "callback",
                                                "id": "manual-poll",
                                                "event": "ride.poll",
                                                "endpoint": f"{base_url}/callbacks/ride-status",
                                                "method": "POST",
                                                "includeAppState": ["activeRideId"],
                                            },
                                        },
                                        {
                                            "type": "button",
                                            "label": "Cancel Ride",
                                            "role": "destructive",
                                            "style": "destructiveButton",
                                            "disabledWhen": "isCancelling",
                                            "action": {
                                                "type": "confirm",
                                                "title": "Cancel this ride?",
                                                "message": "Your driver will be notified and no fee will be charged.",
                                                "confirmLabel": "Cancel Ride",
                                                "cancelLabel": "Keep Ride",
                                                "confirmRole": "destructive",
                                                "onConfirm": {
                                                    "type": "callback",
                                                    "id": "cancel-ride",
                                                    "event": "ride.cancel",
                                                    "endpoint": f"{base_url}/callbacks/cancel",
                                                    "method": "POST",
                                                    "includeAppState": ["activeRideId"],
                                                    "loadingKey": "isCancelling",
                                                },
                                            },
                                        },
                                    ],
                                },
                            ],
                        }
                    ],
                },
            },
            "completed_stage": {
                "title": "Trip Complete",
                "state": {
                    "isSubmittingRating": False,
                    "ratingChoice": "5",
                    "tipChoice": "3",
                },
                "root": {
                    "type": "scroll",
                    "axis": "vertical",
                    "showsIndicators": False,
                    "children": [
                        {
                            "type": "vstack",
                            "alignment": "leading",
                            "spacing": 12,
                            "inlineStyle": {
                                "padding": {"top": 4, "leading": 16, "bottom": 16, "trailing": 16}
                            },
                            "children": [
                                {
                                    "type": "hstack",
                                    "spacing": 8,
                                    "alignment": "center",
                                    "children": [
                                        {
                                            "type": "image",
                                            "systemName": "checkmark.seal.fill",
                                            "inlineStyle": {
                                                "font": "title2",
                                                "foregroundColor": "green",
                                            },
                                        },
                                        {
                                            "type": "vstack",
                                            "alignment": "leading",
                                            "spacing": 2,
                                            "children": [
                                                {
                                                    "type": "text",
                                                    "text": "You've arrived!",
                                                    "style": "stageTitle",
                                                },
                                                {
                                                    "type": "text",
                                                    "text": "{{$app.destinationName}} • {{$app.fareTotal}}",
                                                    "style": "rowSubtitle",
                                                },
                                            ],
                                        },
                                    ],
                                },
                                {
                                    "type": "blockRef",
                                    "ref": "driver-badge",
                                    "props": {
                                        "driverName": "{{$app.driverName}}",
                                        "driverRating": "{{$app.driverRating}}",
                                        "vehicleModel": "{{$app.vehicleModel}}",
                                        "vehiclePlate": "{{$app.vehiclePlate}}",
                                        "etaText": "Done",
                                        "statusLabel": "{{$app.selectedTierName}}",
                                    },
                                    "fallback": {
                                        "type": "skeleton",
                                        "shape": "roundedRectangle",
                                        "height": 74,
                                        "cornerRadius": 14,
                                    },
                                },
                                {
                                    "type": "button",
                                    "label": "View Trip Receipt",
                                    "systemImage": "doc.text.fill",
                                    "style": "secondaryButton",
                                    "action": build_receipt_navigation_action(base_url),
                                },
                                {
                                    "type": "text",
                                    "text": "Rate your driver",
                                    "style": "sectionHeader",
                                },
                                {
                                    "type": "picker",
                                    "bind": "ratingChoice",
                                    "label": "Rating",
                                    "pickerStyle": "segmented",
                                    "options": [
                                        {"label": "1★", "value": "1"},
                                        {"label": "2★", "value": "2"},
                                        {"label": "3★", "value": "3"},
                                        {"label": "4★", "value": "4"},
                                        {"label": "5★", "value": "5"},
                                    ],
                                },
                                {
                                    "type": "text",
                                    "text": "Add a tip",
                                    "style": "sectionHeader",
                                },
                                {
                                    "type": "picker",
                                    "bind": "tipChoice",
                                    "label": "Tip",
                                    "pickerStyle": "segmented",
                                    "options": [
                                        {"label": "No tip", "value": "0"},
                                        {"label": "$2", "value": "2"},
                                        {"label": "$3", "value": "3"},
                                        {"label": "$5", "value": "5"},
                                    ],
                                },
                                {
                                    "type": "button",
                                    "label": "Submit Rating & Finish",
                                    "style": "primaryButton",
                                    "disabledWhen": "isSubmittingRating",
                                    "action": {
                                        "type": "callback",
                                        "id": "rate-ride",
                                        "event": "ride.rate",
                                        "endpoint": f"{base_url}/callbacks/rate",
                                        "method": "POST",
                                        "data": {
                                            "fromState": {
                                                "rating": "ratingChoice",
                                                "tip": "tipChoice",
                                            }
                                        },
                                        "includeAppState": ["activeRideId", "lastReceiptRideId"],
                                        "loadingKey": "isSubmittingRating",
                                    },
                                },
                            ],
                        }
                    ],
                },
            },
        },
    }


STORE = TaxiStore()


class CityCabHandler(BaseHTTPRequestHandler):
    protocol_version = "HTTP/1.1"

    def log_message(self, format: str, *args: Any) -> None:
        if os.environ.get("AGUI_QUIET_LOGS") != "1":
            super().log_message(format, *args)

    def _send_json(
        self,
        payload: Any,
        status: int = 200,
        cache_control: Optional[str] = None,
        enable_etag: bool = False,
    ) -> None:
        body = json.dumps(payload, separators=(",", ":"), sort_keys=True).encode("utf-8")
        etag: Optional[str] = compute_etag(body) if enable_etag else None
        if etag and etag_matches(self.headers.get("If-None-Match"), etag):
            self.send_response(304)
            self.send_header("ETag", etag)
            if cache_control:
                self.send_header("Cache-Control", cache_control)
            self.send_header("Content-Length", "0")
            self.end_headers()
            return

        self.send_response(status)
        self.send_header("Content-Type", "application/json; charset=utf-8")
        self.send_header("Content-Length", str(len(body)))
        if etag:
            self.send_header("ETag", etag)
        if cache_control:
            self.send_header("Cache-Control", cache_control)
        self.end_headers()
        self.wfile.write(body)

    def _read_json_body(self) -> Tuple[Optional[Dict[str, Any]], Optional[str]]:
        raw_len = self.headers.get("Content-Length", "0")
        try:
            length = int(raw_len)
        except ValueError:
            return None, "Invalid Content-Length header"
        if length == 0:
            return {}, None
        raw = self.rfile.read(length)
        try:
            parsed = json.loads(raw.decode("utf-8"))
        except Exception as exc:
            return None, f"Invalid JSON body: {exc}"
        if not isinstance(parsed, dict):
            return None, "Expected JSON object body"
        return parsed, None

    def _load_block(self, block_id: str) -> Optional[Dict[str, Any]]:
        if not BLOCK_ID_RE.match(block_id):
            return None
        path = BLOCKS_DIR / f"{block_id}.json"
        if not path.is_file():
            return None
        return json.loads(path.read_text(encoding="utf-8"))

    def do_GET(self) -> None:
        parsed = urlparse(self.path)
        path = parsed.path

        if path == "/health":
            self._send_json({"ok": True})
            return

        if path in ("/", "/app"):
            base_url = resolve_base_url(self)
            doc = build_boot_document(base_url)
            self._send_json(doc, status=200, cache_control="no-cache", enable_etag=True)
            return

        if path.startswith("/blocks/") and path.endswith(".json"):
            block_id = path[len("/blocks/") : -len(".json")]
            block_obj = self._load_block(block_id)
            if block_obj is None:
                self._send_json({"error": f"Block '{block_id}' not found"}, status=404)
                return
            self._send_json(
                block_obj,
                status=200,
                cache_control="public, max-age=31536000, immutable",
                enable_etag=True,
            )
            return

        if path == "/api/places/search":
            qs = parse_qs(parsed.query)
            q = (qs.get("q") or [""])[0]
            self._send_json({"items": STORE.search_places(q)}, status=200)
            return

        if path.startswith("/trips/"):
            ride_id = path[len("/trips/") :].strip("/")
            receipt_state = STORE.get_receipt_state(ride_id)
            if receipt_state is None:
                self._send_json({"error": f"Trip '{ride_id}' not found"}, status=404)
                return
            cached = parse_cached_blocks(self.headers.get("X-AGUI-Cached-Blocks"))
            if "trip-receipt@1" in cached or "trip-receipt" in cached:
                self._send_json(
                    {
                        "aguiResponse": "0.4",
                        "templateRef": "trip-receipt",
                        "state": receipt_state,
                    },
                    status=200,
                )
                return
            # Cold-cache fallback: return a full AGUIScreen fragment hydrated with live state
            block = self._load_block("trip-receipt")
            if not block or not isinstance(block.get("screen"), dict):
                self._send_json({"error": "Receipt template unavailable"}, status=500)
                return
            screen = copy.deepcopy(block["screen"])
            screen["state"] = {**screen.get("state", {}), **receipt_state}
            self._send_json(screen, status=200)
            return

        self._send_json({"error": f"Not found: {path}"}, status=404)

    def do_POST(self) -> None:
        parsed = urlparse(self.path)
        path = parsed.path
        envelope, err = self._read_json_body()
        if err is not None or envelope is None:
            self._send_json({"error": err or "Bad request"}, status=400)
            return

        payload = envelope.get("payload") if isinstance(envelope.get("payload"), dict) else {}
        app_state = envelope.get("appState") if isinstance(envelope.get("appState"), dict) else {}
        base_url = resolve_base_url(self)

        if path == "/callbacks/quote":
            resp = STORE.build_quote(payload, app_state)
            self._send_json(resp, status=200)
            return

        if path == "/callbacks/book":
            idem_key = self.headers.get("Idempotency-Key")
            resp = STORE.book_ride(payload, app_state, base_url, idem_key)
            self._send_json(resp, status=200)
            return

        if path == "/callbacks/ride-status":
            resp = STORE.poll_ride_status(payload, app_state, base_url)
            if resp is None:
                self._send_json({"error": "Active ride not found"}, status=404)
                return
            self._send_json(resp, status=200)
            return

        if path == "/callbacks/rate":
            resp = STORE.rate_ride(payload, app_state)
            if resp is None:
                self._send_json({"error": "Ride not found for rating"}, status=404)
                return
            self._send_json(resp, status=200)
            return

        if path == "/callbacks/cancel":
            resp = STORE.cancel_ride(payload, app_state)
            if resp is None:
                self._send_json({"error": "Active ride not found for cancellation"}, status=404)
                return
            self._send_json(resp, status=200)
            return

        self._send_json({"error": f"Not found: {path}"}, status=404)


class ReusableThreadingHTTPServer(ThreadingHTTPServer):
    allow_reuse_address = True
    daemon_threads = True


def run_server(host: str = "0.0.0.0", port: Optional[int] = None) -> None:
    listen_port = port if port is not None else int(os.environ.get("PORT", "8080"))
    server = ReusableThreadingHTTPServer((host, listen_port), CityCabHandler)

    def _handle_sig(_signum: int, _frame: Any) -> None:
        threading.Thread(target=server.shutdown, daemon=True).start()

    signal.signal(signal.SIGTERM, _handle_sig)
    signal.signal(signal.SIGINT, _handle_sig)

    print(f"CityCab v0.4 AGUI server listening on http://{host}:{listen_port}", flush=True)
    try:
        server.serve_forever()
    finally:
        server.server_close()


if __name__ == "__main__":
    run_server()
