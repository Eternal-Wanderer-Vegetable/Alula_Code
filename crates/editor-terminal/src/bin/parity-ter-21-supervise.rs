//! Interactive three-generation process fixture. A crash deliberately
//! bypasses cleanup. Even an unsupervised descendant lives at most 90s.
use std::io::{self, BufRead, Write};
use std::process::Command;
use std::time::Duration;

fn main() -> io::Result<()> {
    let role = std::env::args().nth(1).unwrap_or_default();
    if role == "leaf" {
        println!("leaf-ready {}", std::process::id());
        io::stdout().flush()?;
        std::thread::sleep(Duration::from_secs(90));
        return Ok(());
    }
    let mut child = Command::new(std::env::current_exe()?)
        .arg(if role == "branch" { "leaf" } else { "branch" })
        .spawn()?;
    if role == "branch" {
        child.wait()?;
        return Ok(());
    }
    for line in io::stdin().lock().lines() {
        match line?.as_str() {
            "crash" => std::process::exit(23),
            "refuse" => {
                println!("ignoring-input");
                io::stdout().flush()?;
                std::thread::sleep(Duration::from_secs(90));
            }
            "quit" => break,
            text => println!("reply={text}"),
        }
        io::stdout().flush()?;
    }
    child.kill()?;
    child.wait()?;
    Ok(())
}
