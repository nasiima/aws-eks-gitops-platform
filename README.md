# CloudPulse — local application for AWS EKS

A lightweight deployment-status web application with a frontend and REST API, designed to demonstrate **production-grade DevOps practices** through containerisation, Infrastructure as Code (Terraform), Kubernetes orchestration on AWS EKS, CI/CD automation, GitOps, security, observability, and infrastructure reliability.

## Run locally on Mac (VS Code terminal)

```bash
cd aws-eks-gitops/app
python -m pip install -r requirements.txt
python app.py
```

Open **http://127.0.0.1:8080** in your browser.

**Stop:** press `Control + C` in the terminal.

## Check the API

In another terminal:

```bash
curl http://127.0.0.1:8080/health
curl http://127.0.0.1:8080/ready
curl http://127.0.0.1:8080/api/status
```

## Run unit tests

From the project folder with your virtual environment active:

```bash
python -m unittest discover -s tests -v
```

## Environment variables

- `PORT`: default `8080`
- `APP_ENV`: default `local`
- `APP_VERSION`: default `1.0.0`

## Routes

| Path | Purpose |
| --- | --- |
| `/` | Browser dashboard |
| `/health` | HTTP 200 JSON response for liveness checks |
| `/ready` | HTTP 200 JSON response for readiness checks |
| `/api/status` | JSON status and version |

**Note:** This is a local development app, not a production deployment. Later, Docker can use a production WSGI server such as Gunicorn. At that stage, configure probes, security, logging and CI/CD. The current readiness endpoint only indicates the process is answering requests (there are no external dependencies).
