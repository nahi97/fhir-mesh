"""One-off/rerunnable helper: capture real screenshots of the running
Streamlit dashboard for the README. Requires the dashboard already running
(`python -m pipeline.cli dashboard`) and `pip install playwright && playwright
install chromium` -- not part of the app's runtime dependencies, so neither
is in requirements.txt.
"""

from pathlib import Path

from playwright.sync_api import sync_playwright

URL = "http://localhost:8501"
OUT_DIR = Path(__file__).resolve().parent.parent / "docs" / "images"

with sync_playwright() as p:
    browser = p.chromium.launch()
    page = browser.new_page(viewport={"width": 1400, "height": 1000})
    page.goto(URL)
    page.wait_for_load_state("networkidle")
    page.wait_for_timeout(3000)

    OUT_DIR.mkdir(parents=True, exist_ok=True)

    page.screenshot(path=str(OUT_DIR / "dashboard-overview.png"))
    print("saved dashboard-overview.png")

    page.get_by_text("Vitals & labs trend").scroll_into_view_if_needed()
    page.wait_for_timeout(1500)
    page.screenshot(path=str(OUT_DIR / "dashboard-vitals-trend.png"))
    print("saved dashboard-vitals-trend.png")

    page.get_by_text("Social determinants of health").scroll_into_view_if_needed()
    page.wait_for_timeout(1500)
    page.screenshot(path=str(OUT_DIR / "dashboard-sdoh.png"))
    print("saved dashboard-sdoh.png")

    browser.close()
