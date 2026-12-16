"""Unit tests voor flask_app_login: signup, geldige en ongeldige login, hashing.

Starten (vanuit de root van de repo, in een venv met de requirements van flask_app_login):
    python -m unittest discover -s tests -v

De database is een tijdelijk bestand (DATABASE_PATH), zodat de tests nooit
de echte users.db aanraken.
"""
import os
import sys
import tempfile
import unittest

# Tijdelijke database instellen VOOR de import (de app leest DATABASE_PATH bij het laden)
TMP = tempfile.mkdtemp()
os.environ["DATABASE_PATH"] = os.path.join(TMP, "test_users.db")
os.environ["SECRET_KEY"] = "alleen-voor-tests"
sys.path.insert(0, os.path.join(os.path.dirname(__file__), "..", "flask_app_login"))
import flask_app_login  # noqa: E402


class TestLogin(unittest.TestCase):
    def setUp(self):
        self.client = flask_app_login.app.test_client()
        self.client.post("/delete/all")          # elke test start met een lege database

    def signup(self, user="student", pw="Geheim12345"):
        return self.client.post("/signup/v2", data={"username": user, "password": pw})

    def test_database_op_het_juiste_pad(self):
        self.assertEqual(flask_app_login.DB_NAME, os.environ["DATABASE_PATH"])
        self.assertTrue(os.path.exists(os.environ["DATABASE_PATH"]))

    def test_signup_en_geldige_login(self):
        self.assertIn(b"successful", self.signup().data)
        r = self.client.post("/login/v2", data={"username": "student", "password": "Geheim12345"})
        self.assertEqual(r.status_code, 200)
        self.assertIn(b"login successful", r.data)

    def test_ongeldige_login(self):
        self.signup()
        r = self.client.post("/login/v2", data={"username": "student", "password": "fout"})
        self.assertEqual(r.status_code, 401)
        self.assertIn(b"Invalid", r.data)

    def test_dubbele_gebruiker(self):
        self.signup()
        self.assertIn(b"already exists", self.signup().data)

    def test_wachtwoord_wordt_gehasht(self):
        self.signup(pw="Geheim12345")
        db = flask_app_login.get_db()
        rij = db.execute("SELECT SALT, HASH FROM USER_HASH WHERE USERNAME='student'").fetchone()
        db.close()
        self.assertNotIn("Geheim12345", rij["HASH"])     # nooit in klare tekst
        self.assertEqual(len(rij["HASH"]), 64)            # SHA-256 = 64 hex-tekens

    def test_zelfde_wachtwoord_andere_hash(self):
        # door de willekeurige salt
        self.signup("a", "Hetzelfde123")
        self.signup("b", "Hetzelfde123")
        db = flask_app_login.get_db()
        h = [r["HASH"] for r in db.execute("SELECT HASH FROM USER_HASH")]
        db.close()
        self.assertNotEqual(h[0], h[1])

    def test_account_pagina_vraagt_login(self):
        r = self.client.get("/account", follow_redirects=True)
        self.assertIn("Log eerst in", r.get_data(as_text=True))


if __name__ == "__main__":
    unittest.main()
