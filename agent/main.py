"""Strands Agent for AgentCore Evaluation PoC."""

import json
import urllib.request
import urllib.parse
from datetime import datetime, timezone, timedelta

from strands import Agent, tool
from strands.models.bedrock import BedrockModel
from bedrock_agentcore.runtime import BedrockAgentCoreApp

app = BedrockAgentCoreApp()


@tool
def get_weather(city: str) -> str:
    """Get current weather conditions for any city worldwide using Open-Meteo API."""
    try:
        geo_url = (
            "https://geocoding-api.open-meteo.com/v1/search?"
            + urllib.parse.urlencode({"name": city, "count": 1, "language": "en"})
        )
        with urllib.request.urlopen(geo_url, timeout=10) as resp:
            geo_data = json.loads(resp.read())

        if not geo_data.get("results"):
            return f"Could not find location: {city}"

        location = geo_data["results"][0]
        lat = location["latitude"]
        lon = location["longitude"]
        resolved_name = location.get("name", city)
        country = location.get("country", "")

        weather_url = (
            "https://api.open-meteo.com/v1/forecast?"
            + urllib.parse.urlencode({
                "latitude": lat,
                "longitude": lon,
                "current": "temperature_2m,relative_humidity_2m,apparent_temperature,"
                           "weather_code,wind_speed_10m,wind_direction_10m,"
                           "precipitation,cloud_cover",
                "timezone": "auto",
            })
        )
        with urllib.request.urlopen(weather_url, timeout=10) as resp:
            weather_data = json.loads(resp.read())

        current = weather_data["current"]
        units = weather_data["current_units"]

        weather_codes = {
            0: "Clear sky", 1: "Mainly clear", 2: "Partly cloudy",
            3: "Overcast", 45: "Foggy", 48: "Depositing rime fog",
            51: "Light drizzle", 53: "Moderate drizzle", 55: "Dense drizzle",
            61: "Slight rain", 63: "Moderate rain", 65: "Heavy rain",
            71: "Slight snow", 73: "Moderate snow", 75: "Heavy snow",
            80: "Slight rain showers", 81: "Moderate rain showers",
            82: "Violent rain showers", 95: "Thunderstorm",
        }
        condition = weather_codes.get(current["weather_code"], "Unknown")

        return (
            f"Weather for {resolved_name}, {country}:\n"
            f"  Condition: {condition}\n"
            f"  Temperature: {current['temperature_2m']}{units['temperature_2m']}\n"
            f"  Feels like: {current['apparent_temperature']}{units['apparent_temperature']}\n"
            f"  Humidity: {current['relative_humidity_2m']}{units['relative_humidity_2m']}\n"
            f"  Wind: {current['wind_speed_10m']}{units['wind_speed_10m']} "
            f"from {current['wind_direction_10m']}°\n"
            f"  Cloud cover: {current['cloud_cover']}%\n"
            f"  Precipitation: {current['precipitation']}{units['precipitation']}"
        )
    except Exception as e:
        return f"Error fetching weather for {city}: {str(e)}"


@tool
def get_forecast(city: str, days: int = 3) -> str:
    """Get multi-day weather forecast for a city. Days must be between 1 and 7."""
    days = max(1, min(7, days))
    try:
        geo_url = (
            "https://geocoding-api.open-meteo.com/v1/search?"
            + urllib.parse.urlencode({"name": city, "count": 1, "language": "en"})
        )
        with urllib.request.urlopen(geo_url, timeout=10) as resp:
            geo_data = json.loads(resp.read())

        if not geo_data.get("results"):
            return f"Could not find location: {city}"

        location = geo_data["results"][0]
        weather_url = (
            "https://api.open-meteo.com/v1/forecast?"
            + urllib.parse.urlencode({
                "latitude": location["latitude"],
                "longitude": location["longitude"],
                "daily": "temperature_2m_max,temperature_2m_min,precipitation_sum,"
                         "weather_code,wind_speed_10m_max",
                "timezone": "auto",
                "forecast_days": days,
            })
        )
        with urllib.request.urlopen(weather_url, timeout=10) as resp:
            weather_data = json.loads(resp.read())

        daily = weather_data["daily"]
        units = weather_data["daily_units"]
        weather_codes = {
            0: "Clear", 1: "Mainly clear", 2: "Partly cloudy", 3: "Overcast",
            45: "Foggy", 51: "Drizzle", 61: "Rain", 65: "Heavy rain",
            71: "Snow", 80: "Rain showers", 95: "Thunderstorm",
        }
        lines = [f"{days}-day forecast for {location.get('name', city)}:\n"]
        for i in range(len(daily["time"])):
            code = daily["weather_code"][i]
            condition = weather_codes.get(code, f"Code {code}")
            lines.append(
                f"  {daily['time'][i]}: {condition}, "
                f"{daily['temperature_2m_min'][i]}–{daily['temperature_2m_max'][i]}"
                f"{units['temperature_2m_max']}, "
                f"Precip: {daily['precipitation_sum'][i]}{units['precipitation_sum']}, "
                f"Wind: {daily['wind_speed_10m_max'][i]}{units['wind_speed_10m_max']}"
            )
        return "\n".join(lines)
    except Exception as e:
        return f"Error fetching forecast for {city}: {str(e)}"


@tool
def calculate(expression: str) -> str:
    """Evaluate a mathematical expression."""
    import math
    safe_names = {
        "sqrt": math.sqrt, "abs": abs, "round": round,
        "sin": math.sin, "cos": math.cos, "tan": math.tan,
        "log": math.log, "log10": math.log10, "log2": math.log2,
        "pi": math.pi, "e": math.e, "pow": pow, "min": min, "max": max,
    }
    try:
        result = eval(expression, {"__builtins__": {}}, safe_names)
        if isinstance(result, float) and result == int(result) and abs(result) < 1e15:
            return str(int(result))
        return f"{result:.6g}" if isinstance(result, float) else str(result)
    except Exception as e:
        return f"Error: {str(e)}"


@tool
def unit_convert(value: float, from_unit: str, to_unit: str) -> str:
    """Convert between common units."""
    conversions = {
        ("c", "f"): lambda v: v * 9 / 5 + 32,
        ("f", "c"): lambda v: (v - 32) * 5 / 9,
        ("km", "mi"): lambda v: v * 0.621371,
        ("mi", "km"): lambda v: v * 1.60934,
        ("kg", "lb"): lambda v: v * 2.20462,
        ("lb", "kg"): lambda v: v * 0.453592,
        ("l", "gal"): lambda v: v * 0.264172,
        ("gal", "l"): lambda v: v * 3.78541,
        ("kmh", "mph"): lambda v: v * 0.621371,
        ("mph", "kmh"): lambda v: v * 1.60934,
    }
    from_key = from_unit.lower().replace("/", "").replace(" ", "")
    to_key = to_unit.lower().replace("/", "").replace(" ", "")
    converter = conversions.get((from_key, to_key))
    if converter is None:
        return f"Unsupported conversion: {from_unit} to {to_unit}"
    return f"{value} {from_unit} = {converter(value):.4g} {to_unit}"


@tool
def get_time(location: str) -> str:
    """Get current date and time for a city or timezone."""
    city_timezones = {
        "new york": -4, "los angeles": -7, "chicago": -5, "london": 1,
        "paris": 2, "tokyo": 9, "singapore": 8, "sydney": 10,
        "mumbai": 5.5, "dubai": 4, "hong kong": 8, "seoul": 9,
    }
    key = location.lower().strip()
    offset = city_timezones.get(key)
    if offset is None:
        return f"Unknown location: '{location}'."
    hours = int(offset)
    minutes = int((offset - hours) * 60)
    tz_info = timezone(timedelta(hours=hours, minutes=minutes))
    now = datetime.now(tz_info)
    return (
        f"Current time in {location}: "
        f"{now.strftime('%A, %B %d, %Y %I:%M:%S %p')} "
        f"(UTC{'+' if offset >= 0 else ''}{offset:g})"
    )


model = BedrockModel(
    model_id="us.amazon.nova-pro-v1:0",
    region_name="us-east-1",
)

agent = Agent(
    model=model,
    tools=[get_weather, get_forecast, calculate, unit_convert, get_time],
    system_prompt=(
        "You are a helpful assistant with weather, math, unit conversion, and time tools. "
        "Be concise and accurate."
    ),
)


@app.entrypoint
def handler(request):
    prompt = request.get("prompt", "")
    result = agent(prompt)
    return str(result)


if __name__ == "__main__":
    app.run()
