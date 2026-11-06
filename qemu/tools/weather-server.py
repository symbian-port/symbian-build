#!/usr/bin/env python3
"""
weather-server.py - Host HTTP service providing Google Weather XML API for Syborg.

Listens on port 8080 (accessible from QEMU guest at 192.168.0.1:8080).
Provides deterministic XML forecasts for WeatherInfo smoke testing and can
optionally forward to Open-Meteo when live internet connectivity is available.
"""

import sys
import urllib.parse
from http.server import HTTPServer, BaseHTTPRequestHandler
import json
import urllib.request

WEATHER_TEMPLATES = {
    "helsinki": {
        "city": "Helsinki",
        "temp_c": "10",
        "temp_f": "50",
        "condition": "Partly Cloudy",
        "humidity": "Humidity: 75%",
        "icon": "/ig/images/weather/partly_cloudy.gif",
        "wind": "Wind: NW at 5 mph",
        "forecast": [
            ("Mon", "6", "12", "mostly_sunny", "Mostly Sunny"),
            ("Tue", "5", "11", "chance_of_rain", "Chance of Rain"),
            ("Wed", "4", "10", "sunny", "Sunny"),
            ("Thu", "7", "13", "partly_cloudy", "Partly Cloudy"),
        ]
    },
    "berlin": {
        "city": "Berlin",
        "temp_c": "14",
        "temp_f": "57",
        "condition": "Mostly Sunny",
        "humidity": "Humidity: 60%",
        "icon": "/ig/images/weather/mostly_sunny.gif",
        "wind": "Wind: W at 8 mph",
        "forecast": [
            ("Mon", "9", "16", "sunny", "Sunny"),
            ("Tue", "10", "17", "partly_cloudy", "Partly Cloudy"),
            ("Wed", "8", "15", "cloudy", "Cloudy"),
            ("Thu", "7", "14", "chance_of_rain", "Chance of Rain"),
        ]
    },
    "brisbane": {
        "city": "Brisbane",
        "temp_c": "24",
        "temp_f": "75",
        "condition": "Sunny",
        "humidity": "Humidity: 55%",
        "icon": "/ig/images/weather/sunny.gif",
        "wind": "Wind: SE at 10 mph",
        "forecast": [
            ("Mon", "18", "26", "sunny", "Sunny"),
            ("Tue", "19", "27", "sunny", "Sunny"),
            ("Wed", "17", "25", "mostly_sunny", "Mostly Sunny"),
            ("Thu", "18", "26", "partly_cloudy", "Partly Cloudy"),
        ]
    },
    "oslo": {
        "city": "Oslo",
        "temp_c": "8",
        "temp_f": "46",
        "condition": "Cloudy",
        "humidity": "Humidity: 80%",
        "icon": "/ig/images/weather/cloudy.gif",
        "wind": "Wind: N at 4 mph",
        "forecast": [
            ("Mon", "3", "9", "cloudy", "Cloudy"),
            ("Tue", "2", "8", "chance_of_rain", "Chance of Rain"),
            ("Wed", "4", "10", "partly_cloudy", "Partly Cloudy"),
            ("Thu", "5", "11", "mostly_sunny", "Mostly Sunny"),
        ]
    },
    "sandiego": {
        "city": "San Diego",
        "temp_c": "22",
        "temp_f": "72",
        "condition": "Mostly Sunny",
        "humidity": "Humidity: 65%",
        "icon": "/ig/images/weather/mostly_sunny.gif",
        "wind": "Wind: WSW at 7 mph",
        "forecast": [
            ("Mon", "16", "23", "sunny", "Sunny"),
            ("Tue", "15", "22", "mostly_sunny", "Mostly Sunny"),
            ("Wed", "16", "24", "sunny", "Sunny"),
            ("Thu", "17", "23", "partly_cloudy", "Partly Cloudy"),
        ]
    },
    "syborg": {
        "city": "Syborg",
        "temp_c": "20",
        "temp_f": "68",
        "condition": "Sunny",
        "humidity": "Humidity: 50%",
        "icon": "/ig/images/weather/sunny.gif",
        "wind": "Wind: Calm",
        "forecast": [
            ("Mon", "15", "22", "sunny", "Sunny"),
            ("Tue", "14", "21", "mostly_sunny", "Mostly Sunny"),
            ("Wed", "16", "23", "sunny", "Sunny"),
            ("Thu", "15", "22", "sunny", "Sunny"),
        ]
    }
}

def generate_xml(info):
    lines = [
        '<?xml version="1.0" encoding="utf-8"?>',
        '<xml_api_reply version="1">',
        '  <weather module_id="0" tab_id="0" mobile_row="0" mobile_zipped="1" row="0" section="0">',
        '    <forecast_information>',
        f'      <city data="{info["city"]}"/>',
        f'      <postal_code data="{info["city"]}"/>',
        '      <latitude_e6 data=""/>',
        '      <longitude_e6 data=""/>',
        '      <forecast_date data="2026-10-25"/>',
        '      <current_date_time data="2026-10-25 12:00:00"/>',
        '      <unit_system data="SI"/>',
        '    </forecast_information>',
        '    <current_conditions>',
        f'      <condition data="{info["condition"]}"/>',
        f'      <temp_f data="{info["temp_f"]}"/>',
        f'      <temp_c data="{info["temp_c"]}"/>',
        f'      <humidity data="{info["humidity"]}"/>',
        f'      <icon data="{info["icon"]}"/>',
        f'      <wind_condition data="{info["wind"]}"/>',
        '    </current_conditions>'
    ]
    for day, low, high, icon, cond in info["forecast"]:
        lines.extend([
            '    <forecast_conditions>',
            f'      <day_of_week data="{day}"/>',
            f'      <low data="{low}"/>',
            f'      <high data="{high}"/>',
            f'      <icon data="/ig/images/weather/{icon}.gif"/>',
            f'      <condition data="{cond}"/>',
            '    </forecast_conditions>'
        ])
    lines.extend([
        '  </weather>',
        '</xml_api_reply>\n'
    ])
    return '\n'.join(lines)


class WeatherHandler(BaseHTTPRequestHandler):
    def do_GET(self):
        parsed = urllib.parse.urlparse(self.path)
        params = urllib.parse.parse_qs(parsed.query)

        city_param = params.get("weather", ["Helsinki"])[0]
        # Clean city name
        clean_key = "".join(c for c in city_param.lower() if c.isalnum())
        info = WEATHER_TEMPLATES.get(clean_key)
        if not info:
            # Default fallback template
            info = {
                "city": city_param.title(),
                "temp_c": "18",
                "temp_f": "64",
                "condition": "Partly Cloudy",
                "humidity": "Humidity: 60%",
                "icon": "/ig/images/weather/partly_cloudy.gif",
                "wind": "Wind: SW at 6 mph",
                "forecast": [
                    ("Mon", "12", "19", "partly_cloudy", "Partly Cloudy"),
                    ("Tue", "11", "18", "mostly_sunny", "Mostly Sunny"),
                    ("Wed", "10", "17", "cloudy", "Cloudy"),
                    ("Thu", "12", "20", "sunny", "Sunny"),
                ]
            }

        response_xml = generate_xml(info).encode("utf-8")
        self.send_response(200)
        self.send_header("Content-Type", "text/xml; charset=utf-8")
        self.send_header("Content-Length", str(len(response_xml)))
        self.send_header("Connection", "close")
        self.end_headers()
        self.wfile.write(response_xml)
        print(f"[WEATHER_SERVER] GET {self.path} -> 200 OK (city='{info['city']}', temp={info['temp_c']}C)", flush=True)

    def log_message(self, format, *args):
        # Suppress default noisy access logs in favor of our [WEATHER_SERVER] tag
        pass


def main():
    port = 8080
    host = "0.0.0.0"
    for i, arg in enumerate(sys.argv):
        if arg == "--port" and i + 1 < len(sys.argv):
            port = int(sys.argv[i + 1])
        elif arg == "--host" and i + 1 < len(sys.argv):
            host = sys.argv[i + 1]

    server = HTTPServer((host, port), WeatherHandler)
    print(f"[WEATHER_SERVER] Listening on {host}:{port}...", flush=True)
    try:
        server.serve_forever()
    except KeyboardInterrupt:
        pass
    finally:
        server.server_close()


if __name__ == "__main__":
    main()
