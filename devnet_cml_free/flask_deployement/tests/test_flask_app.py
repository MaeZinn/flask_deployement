"""Unit tests voor flask_app (zonder netwerk, zonder server).

Starten (vanuit de root van de repo, in een venv met de requirements van flask_app):
    python -m unittest discover -s tests -v

Flask heeft een ingebouwde "test client": die stuurt een aanvraag rechtstreeks
naar de app in hetzelfde Python-proces. Er draait dus geen echte server.
"""
import os
import sys
import unittest
from unittest import mock

# De map flask_app op het importpad zetten, zodat "import flask_app" werkt
sys.path.insert(0, os.path.join(os.path.dirname(__file__), "..", "flask_app"))
import flask_app  # noqa: E402


class TestFlaskApp(unittest.TestCase):
    def setUp(self):
        self.client = flask_app.microweb_app.test_client()

    def test_health_geeft_versie(self):
        r = self.client.get("/health")
        self.assertEqual(r.status_code, 200)
        self.assertEqual(r.get_json()["version"], flask_app.APP_VERSION)

    def test_versie_staat_op_de_pagina(self):
        # get_weather vervangen door een vaste waarde: een unit test mag niet
        # afhangen van internet (de echte weer-API test je in de end-to-end test)
        with mock.patch.object(flask_app, "get_weather", return_value=None):
            r = self.client.get("/time")
        self.assertEqual(r.status_code, 200)
        self.assertIn(f"Versie {flask_app.APP_VERSION}", r.get_data(as_text=True))

    def test_kaart(self):
        r = self.client.get("/map")
        self.assertEqual(r.status_code, 200)
        self.assertIn("leaflet", r.get_data(as_text=True).lower())

    def test_onbekende_pagina_geeft_404(self):
        self.assertEqual(self.client.get("/bestaat-niet").status_code, 404)


if __name__ == "__main__":
    unittest.main()
