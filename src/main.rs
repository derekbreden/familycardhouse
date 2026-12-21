use axum::{
    Json, Router,
    extract::{DefaultBodyLimit, Request, State},
    http::{HeaderMap, StatusCode, header},
    middleware::{self, Next},
    response::{Html, Response},
    routing::{get, post},
};
use family_card_house::{PLAYERS, Table};
use fch_core::ConnectionMode;
use fch_host::{HostConfig, HostRuntime};
use fch_net::{
    DEFAULT_RELAY_BASE_URL, IngressConfig, IngressManager, IngressOptions, RelayTarget,
};
use serde::Deserialize;
use std::net::SocketAddr;
use std::path::PathBuf;
use std::sync::{Arc, Mutex};
use tokio::net::TcpListener;

struct House {
    address: String,
    tickets: [String; 5],
    table: Mutex<Table>,
}

type Shared = Arc<House>;

impl House {
    fn seat(&self, headers: &HeaderMap) -> Result<usize, StatusCode> {
        let key = headers
            .get(header::AUTHORIZATION)
            .and_then(|h| h.to_str().ok())
            .and_then(|s| s.strip_prefix("Bearer "))
            .ok_or(StatusCode::UNAUTHORIZED)?;
        self.tickets
            .iter()
            .position(|t| t == key)
            .ok_or(StatusCode::UNAUTHORIZED)
    }
}

async fn local(State(h): State<Shared>, req: Request, next: Next) -> Result<Response, StatusCode> {
    let headers = req.headers();
    if !headers
        .get(header::HOST)
        .is_some_and(|host| host == h.address.as_str())
        || headers
            .get(header::ORIGIN)
            .is_some_and(|o| o != format!("http://{}", h.address).as_str())
    {
        return Err(StatusCode::FORBIDDEN);
    }
    let mut response = next.run(req).await;
    for (k, v) in [
        ("cache-control", "no-store"),
        ("referrer-policy", "no-referrer"),
        (
            "content-security-policy",
            "default-src 'self'; frame-ancestors 'none'; base-uri 'none'; object-src 'none'; form-action 'none'",
        ),
        ("x-content-type-options", "nosniff"),
    ] {
        response.headers_mut().insert(k, v.parse().unwrap());
    }
    Ok(response)
}

type Reply = Result<Json<serde_json::Value>, StatusCode>;

async fn view(State(h): State<Shared>, headers: HeaderMap) -> Reply {
    let seat = h.seat(&headers)?;
    let game = h.table.lock().unwrap();
    Ok(Json(
        serde_json::json!({"players":PLAYERS, "view":game.view(seat)}),
    ))
}

#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
struct Move {
    card: u8,
    version: usize,
}

async fn play(State(h): State<Shared>, headers: HeaderMap, Json(action): Json<Move>) -> Reply {
    let seat = h.seat(&headers)?;
    let mut game = h.table.lock().unwrap();
    game.play(seat, action.card, action.version)
        .map_err(|_| StatusCode::CONFLICT)?;
    Ok(Json(
        serde_json::json!({"players":PLAYERS, "view":game.view(seat)}),
    ))
}

fn rehearsal_app(house: Shared) -> Router {
    Router::new()
        .route("/", get(async || Html(include_str!("table.html"))))
        .route(
            "/house.css",
            get(async || {
                (
                    [(header::CONTENT_TYPE, "text/css")],
                    include_str!("../site/house.css"),
                )
            }),
        )
        .route(
            "/table.js",
            get(async || {
                (
                    [(header::CONTENT_TYPE, "text/javascript")],
                    include_str!("table.js"),
                )
            }),
        )
        .route(
            "/icon.svg",
            get(async || {
                (
                    [(header::CONTENT_TYPE, "image/svg+xml")],
                    include_str!("../site/icon.svg"),
                )
            }),
        )
        .route("/api/state", get(view))
        .route("/api/play", post(play))
        .layer(DefaultBodyLimit::max(1024))
        .layer(middleware::from_fn_with_state(house.clone(), local))
        .with_state(house)
}

struct ServeArgs {
    house_path: PathBuf,
    house_name: String,
    host_name: String,
    bind: String,
    port: u16,
    relay_url: String,
    offline_services: bool,
    prefer_direct: bool,
    desktop_token: Option<String>,
}

fn parse_serve_args(args: &[String]) -> Result<ServeArgs, String> {
    let mut out = ServeArgs {
        house_path: PathBuf::from("family.fchhouse"),
        house_name: "Family Card House".to_string(),
        host_name: "Host".to_string(),
        bind: "127.0.0.1".to_string(),
        port: 0,
        relay_url: DEFAULT_RELAY_BASE_URL.to_string(),
        offline_services: false,
        prefer_direct: true,
        desktop_token: std::env::var("FCH_DESKTOP_TOKEN").ok().filter(|s| !s.is_empty()),
    };
    let mut i = 0;
    while i < args.len() {
        match args[i].as_str() {
            "--house" => {
                i += 1;
                out.house_path = PathBuf::from(args.get(i).ok_or("--house requires a path")?);
            }
            "--house-name" => {
                i += 1;
                out.house_name = args.get(i).ok_or("--house-name requires a value")?.clone();
            }
            "--host-name" => {
                i += 1;
                out.host_name = args.get(i).ok_or("--host-name requires a value")?.clone();
            }
            "--bind" => {
                i += 1;
                out.bind = args.get(i).ok_or("--bind requires an IP")? .clone();
            }
            "--port" => {
                i += 1;
                out.port = args
                    .get(i)
                    .ok_or("--port requires a number")?
                    .parse()
                    .map_err(|_| "--port must be a valid u16")?;
            }
            "--relay" => {
                i += 1;
                out.relay_url = args.get(i).ok_or("--relay requires a URL")?.clone();
            }
            "--offline-services" => {
                out.offline_services = true;
            }
            "--no-direct" => {
                out.prefer_direct = false;
            }
            "--desktop-token" => {
                i += 1;
                out.desktop_token = Some(args.get(i).ok_or("--desktop-token requires a value")?.clone());
            }
            other => return Err(format!("Unknown serve argument: {other}")),
        }
        i += 1;
    }
    Ok(out)
}

fn lan_invite_base(listener: SocketAddr, detected: &str) -> Option<String> {
    let ip = listener.ip();
    if ip.is_loopback() {
        None
    } else if ip.is_unspecified() {
        Some(detected.trim_end_matches('/').to_owned())
    } else {
        Some(format!("http://{listener}"))
    }
}

async fn run_full_house(args: &[String]) -> std::io::Result<()> {
    let opts = match parse_serve_args(args) {
        Ok(o) => o,
        Err(msg) => {
            eprintln!("{msg}");
            std::process::exit(2);
        }
    };

    let bind_addr = format!("{}:{}", opts.bind, opts.port);
    let listener = TcpListener::bind(&bind_addr).await?;
    let local_addr = listener.local_addr()?;

    let runtime = HostRuntime::open(HostConfig {
        house_path: opts.house_path.clone(),
        house_name: opts.house_name.clone(),
        host_name: opts.host_name.clone(),
        desktop_token: opts.desktop_token,
        initial_mode: if opts.offline_services {
            ConnectionMode::OfflineLoopback
        } else {
            ConnectionMode::LanLocal
        },
        public_base_url: None,
        network_detail: "Starting house connection…".to_string(),
        ..HostConfig::default()
    })
    .map_err(|e| std::io::Error::new(std::io::ErrorKind::Other, e))?;

    let (house_id, house_name, relay_auth, _host_token, invite_code) = runtime.house_summary();

    let mut ingress_cfg = IngressConfig::new(local_addr.port(), house_id.clone(), relay_auth);
    ingress_cfg.relay_base_url = opts.relay_url.clone();
    ingress_cfg.offline_services = opts.offline_services;
    ingress_cfg.prefer_direct = opts.prefer_direct;

    let ingress_opts = IngressOptions {
        relay_target: Some(RelayTarget::LocalWebSocket {
            local_port: local_addr.port(),
            default_path: "/ws".to_string(),
        }),
        ..IngressOptions::default()
    };

    let ingress = match IngressManager::start_with_options(ingress_cfg, ingress_opts).await {
        Ok(mgr) => {
            let st = mgr.status().clone();
            runtime.set_network_state(
                st.mode,
                st.public_url
                    .clone()
                    .or_else(|| lan_invite_base(local_addr, &st.lan_url)),
                st.direct_attempt_summary.clone(),
                Some(st.ice_servers.clone()),
            );
            Some(mgr)
        }
        Err(err) => {
            runtime.set_network_state(
                ConnectionMode::LanLocal,
                None,
                format!("Local/LAN only ({err})"),
                None,
            );
            None
        }
    };

    println!("Family Card House | {house_name}");
    println!("Local: http://127.0.0.1:{}/", local_addr.port());
    if let Some(ref mgr) = ingress {
        let st = mgr.status();
        if !invite_code.is_empty() {
            if let Some(base) = lan_invite_base(local_addr, &st.lan_url) {
                println!("LAN: {base}/join/{invite_code}");
            }
            if let Some(pub_url) = &st.public_url {
                let trimmed = pub_url.trim_end_matches('/');
                if trimmed.contains("/join/") {
                    println!("Invite: {trimmed}?invite={invite_code}");
                } else {
                    println!("Invite: {trimmed}/join/{invite_code}");
                }
            }
        }
        println!("Mode: {:?} ({})", st.mode, st.direct_attempt_summary);
    }

    let app = fch_host::router(runtime).into_make_service_with_connect_info::<SocketAddr>();
    let serve_result = axum::serve(listener, app)
        .with_graceful_shutdown(async {
            let _ = tokio::signal::ctrl_c().await;
        })
        .await;

    if let Some(mgr) = ingress {
        mgr.shutdown().await;
    }
    serve_result
}

#[tokio::main]
async fn main() -> std::io::Result<()> {
    let args: Vec<String> = std::env::args().skip(1).collect();
    match args.first().map(String::as_str) {
        Some("serve") => return run_full_house(&args[1..]).await,
        None => {}
        _ => {
            eprintln!("Usage:");
            eprintln!("  family-card-house           # five-seat local rehearsal");
            eprintln!("  family-card-house serve     # full six-game Family Card House server");
            std::process::exit(2);
        }
    }

    let listener = TcpListener::bind("127.0.0.1:0").await?;
    let house = Arc::new(House {
        address: listener.local_addr()?.to_string(),
        tickets: std::array::from_fn(|_| format!("{:032x}", rand::random::<u128>())),
        table: Mutex::new(Table::default()),
    });
    println!("Family Card House | Private rehearsal on this computer only");
    for (name, ticket) in PLAYERS.iter().zip(&house.tickets) {
        println!("{name}: http://{}/#{ticket}", house.address);
    }
    println!("Open one link per tab. Keep these seat keys private. Ctrl+C closes the table.");
    axum::serve(listener, rehearsal_app(house)).await
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn invitations_follow_the_actual_listener() {
        let lan = "http://192.0.2.3:8100";
        let base = |addr: &str| lan_invite_base(addr.parse().unwrap(), lan);
        assert_eq!(base("127.0.0.1:8100"), None);
        assert_eq!(base("0.0.0.0:8100").as_deref(), Some(lan));
        assert_eq!(
            base("192.0.2.4:8100").as_deref(),
            Some("http://192.0.2.4:8100")
        );
    }
}
