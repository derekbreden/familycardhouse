use axum::{
    Json, Router,
    extract::{DefaultBodyLimit, Request, State},
    http::{HeaderMap, StatusCode, header},
    middleware::{self, Next},
    response::{Html, Response},
    routing::{get, post},
};
use family_card_house::{PLAYERS, Table};
use serde::Deserialize;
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

fn app(house: Shared) -> Router {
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
                    include_str!("../site/table.js"),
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

#[tokio::main(flavor = "current_thread")]
async fn main() -> std::io::Result<()> {
    match std::env::args().nth(1).as_deref() {
        Some("--preview") => return std::fs::write("site/deal.js", family_card_house::preview()),
        None => {}
        _ => {
            eprintln!("Run with no arguments to deal locally or --preview to export the example.");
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
    axum::serve(listener, app(house)).await
}
