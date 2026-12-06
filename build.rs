fn main() {
    #[cfg(target_os = "windows")]
    {
        let mut res = winres::WindowsResource::new();
        res.set_icon("aegis.ico");
        res.set("ProductName", "Aegis Pro");
        res.set("FileDescription", "Aegis Pro Streaming Client");
        res.compile().expect("Failed to compile Windows icon resource");
    }
}
