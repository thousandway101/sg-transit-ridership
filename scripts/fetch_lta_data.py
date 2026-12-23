"""
fetch_lta_data.py
Downloads raw data from LTA DataMall into data/raw/.

What it downloads:
  1. Bus stops     (code, road, description, lat/lon)   -> data/raw/bus_stops.csv
  2. Bus routes    (service, direction, stop sequence)  -> data/raw/bus_routes.csv
  3. Passenger volume by bus stop   (monthly, hourly)   -> data/raw/passenger_volume/bus/
  4. Passenger volume by train stn  (monthly, hourly)   -> data/raw/passenger_volume/train/

Run from the project root with the venv active:
    python scripts/fetch_lta_data.py
"""

import io
import os
import sys
import time
import zipfile
from datetime import date
from pathlib import Path

import pandas as pd
import requests
from dotenv import load_dotenv

# ---------- Settings ----------
BASE_URL = "https://datamall2.mytransport.sg/ltaodataservice"
PROJECT_ROOT = Path(__file__).resolve().parent.parent
RAW_DIR = PROJECT_ROOT / "data" / "raw"
MONTHS_TO_TRY = 4          # LTA keeps only the last ~3 months; we try 4 to be safe
PAGE_SIZE = 500            # DataMall returns 500 records per call
PAUSE_SECONDS = 0.3        # small pause between calls to be polite to the API

load_dotenv(PROJECT_ROOT / ".env")
API_KEY = os.getenv("LTA_API_KEY")
if not API_KEY:
    sys.exit("LTA_API_KEY not found. Check your .env file in the project root.")

HEADERS = {"AccountKey": API_KEY, "accept": "application/json"}


# ---------- Helpers ----------
def get_json(endpoint, params=None):
    """Call one DataMall endpoint and return the parsed JSON."""
    url = f"{BASE_URL}/{endpoint}"
    resp = requests.get(url, headers=HEADERS, params=params, timeout=60)
    if resp.status_code == 401:
        sys.exit("401 Unauthorized: your API key was rejected. Re-check it in .env.")
    resp.raise_for_status()
    return resp.json()


def fetch_all_pages(endpoint):
    """Page through an endpoint using $skip until no more records come back."""
    records, skip = [], 0
    while True:
        batch = get_json(endpoint, params={"$skip": skip}).get("value", [])
        if not batch:
            break
        records.extend(batch)
        print(f"  {endpoint}: {len(records):,} records so far")
        skip += PAGE_SIZE
        time.sleep(PAUSE_SECONDS)
    return pd.DataFrame(records)


def recent_months(n):
    """Return the last n months as 'YYYYMM' strings, newest first (skips the current month)."""
    today = date.today()
    y, m = today.year, today.month
    months = []
    for _ in range(n):
        m -= 1
        if m == 0:
            y, m = y - 1, 12
        months.append(f"{y}{m:02d}")
    return months


def download_passenger_volume(endpoint, out_dir):
    """PV endpoints return a short-lived download link to a zipped CSV. Grab it immediately."""
    out_dir.mkdir(parents=True, exist_ok=True)
    for yyyymm in recent_months(MONTHS_TO_TRY):
        target = out_dir / f"{endpoint.replace('/', '_')}_{yyyymm}.csv"
        if target.exists():
            print(f"  {yyyymm}: already downloaded, skipping")
            continue
        try:
            data = get_json(endpoint, params={"Date": yyyymm})
            link = data["value"][0]["Link"]
        except (requests.HTTPError, KeyError, IndexError):
            print(f"  {yyyymm}: not available from LTA (normal for older/newest months)")
            continue

        zip_resp = requests.get(link, timeout=300)   # link expires in ~5 minutes
        zip_resp.raise_for_status()
        with zipfile.ZipFile(io.BytesIO(zip_resp.content)) as zf:
            csv_name = next(n for n in zf.namelist() if n.lower().endswith(".csv"))
            target.write_bytes(zf.read(csv_name))
        print(f"  {yyyymm}: saved {target.name} ({target.stat().st_size / 1e6:.1f} MB)")
        time.sleep(PAUSE_SECONDS)


# ---------- Main ----------
def main():
    RAW_DIR.mkdir(parents=True, exist_ok=True)

    print("1/4 Bus stops")
    stops = fetch_all_pages("BusStops")
    # dtype note: BusStopCode must stay text, or leading zeros (e.g. 01012) get lost
    stops.to_csv(RAW_DIR / "bus_stops.csv", index=False)
    print(f"  saved bus_stops.csv ({len(stops):,} rows)\n")

    print("2/4 Bus routes")
    routes = fetch_all_pages("BusRoutes")
    routes.to_csv(RAW_DIR / "bus_routes.csv", index=False)
    print(f"  saved bus_routes.csv ({len(routes):,} rows)\n")

    print("3/4 Passenger volume - bus stops")
    download_passenger_volume("PV/Bus", RAW_DIR / "passenger_volume" / "bus")
    print()

    print("4/4 Passenger volume - train stations")
    download_passenger_volume("PV/Train", RAW_DIR / "passenger_volume" / "train")

    print("\nDone. Files are in data/raw/")


if __name__ == "__main__":
    main()
