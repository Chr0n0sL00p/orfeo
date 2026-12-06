fn main() {
    #[cfg(target_os = "windows")]
    {
        let mut res = winres::WindowsResource::new();
        res.set_icon("assets/orfeo.ico");
        res.set("ProductName", "Orfeo");
        res.set("FileDescription", "Orfeo - Reproductor Acustico Navidrome");
        res.compile().expect("Failed to compile Windows icon resource");
    }
}
