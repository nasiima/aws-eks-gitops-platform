from datetime import datetime, timezone
from flask import Flask, jsonify, render_template
import os

app = Flask(__name__)


def status_payload():
    return {
        "service": "eks-status-app",
        "environment": os.getenv("APP_ENV", "local"),
        "version": os.getenv("APP_VERSION", "1.0.0"),
        "timestamp": datetime.now(timezone.utc).isoformat(),
    }


@app.get("/")
def home():
    return render_template("index.html")


@app.get("/health")
def health():
    return jsonify({"status": "healthy", **status_payload()}), 200


@app.get("/ready")
def ready():
    return jsonify({"status": "ready"}), 200


@app.get("/api/status")
def api_status():
    return jsonify({"message": "Application is running", **status_payload()}), 200


if __name__ == "__main__":
    port = int(os.getenv("PORT", "8080"))
    app.run(host="0.0.0.0", port=port, debug=False)
