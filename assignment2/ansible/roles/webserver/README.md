# webserver

Idempotent Ansible role that installs Nginx, creates an unprivileged application account, renders the web landing page and Nginx configuration from Jinja2 templates backed by `defaults/main.yml`, and ensures the `nginx` systemd service is enabled and running.

## Role Variables

Defined in `defaults/main.yml`:
- `app_name`: Application identifier (`acs730-web`)
- `app_user`: Unprivileged owner account for the web root (`acs730web`)
- `app_dir`: Document root directory (`/opt/acs730-web`)
- `app_port`: HTTP listening port (`80`)
- `nginx_worker_processes`: Nginx worker count (`auto`)
- `nginx_worker_connections`: Nginx connections per worker (`1024`)
- `site_title`: HTML page title and heading
- `site_subtitle`: HTML subtitle description
- `app_version`: Application version string (`1.0.0`)
- `health_path`: Healthcheck route (`/healthz`)
- `provisioning_method`: Provisioning label rendered on the page (`ansible-converge` or `golden-ami`)
