use serde::{Deserialize, Serialize};
use std::{fs, io, path::{Component, Path, PathBuf}, time::{Duration, Instant, SystemTime, UNIX_EPOCH}};

const MAX_RETRIES: u8 = 3;

#[derive(Serialize, Deserialize)]
pub struct Job {
    pub peer: String,
    pub label: String,
    pub retries: u8,
    pub manual: bool,
    names: Vec<String>,
    #[serde(skip)]
    directory: PathBuf,
    #[serde(skip)]
    ready: Option<Instant>,
}

impl Job {
    pub fn create(root: &Path, peer: String, label: String, paths: &[String]) -> io::Result<Self> {
        fs::create_dir_all(root)?;
        let directory = root.join(SystemTime::now().duration_since(UNIX_EPOCH).unwrap_or_default().as_nanos().to_string());
        fs::create_dir(&directory)?;
        let mut job = Self { peer, label, directory, retries: 0, manual: false, names: vec![], ready: None };
        if let Err(error) = job.stage(paths) {
            let _ = fs::remove_dir_all(&job.directory);
            return Err(error);
        }
        Ok(job)
    }

    fn stage(&mut self, paths: &[String]) -> io::Result<()> {
        for (index, source) in paths.iter().enumerate() {
            let source = Path::new(source);
            let name = source.file_name().and_then(|n| n.to_str()).ok_or(io::ErrorKind::InvalidInput)?;
            if !source.symlink_metadata()?.is_file() { return Err(io::ErrorKind::InvalidInput.into()); }
            let folder = self.directory.join(index.to_string());
            fs::create_dir(&folder)?;
            let target = folder.join(name);
            // The picker already made private copies. Keep the bytes when its cache entries are removed.
            if fs::hard_link(source, &target).is_err() { fs::copy(source, &target)?; }
            self.names.push(name.to_owned());
        }
        self.save()
    }

    pub fn restore(root: &Path) -> io::Result<Vec<Self>> {
        fs::create_dir_all(root)?;
        let mut jobs = vec![];
        for entry in fs::read_dir(root)? {
            let entry = entry?;
            if !entry.file_type()?.is_dir() || entry.file_name().to_string_lossy().parse::<u128>().is_err() { continue; }
            let directory = entry.path();
            let manifest = directory.join("job.json");
            if !manifest.try_exists()? {
                fs::remove_dir_all(directory)?;
                continue;
            }
            let mut job: Self = serde_json::from_slice(&fs::read(manifest)?)?;
            job.directory = directory;
            job.schedule();
            jobs.push(job);
        }
        Ok(jobs)
    }

    pub fn id(&self) -> String {
        self.directory.file_name().unwrap().to_string_lossy().into_owned()
    }

    pub fn paths(&self) -> io::Result<Vec<String>> {
        let mut paths = Vec::new();
        for (index, name) in self.names.iter().enumerate() {
            if !matches!(Path::new(name).components().next(), Some(Component::Normal(part)) if part == name.as_str()) {
                return Err(io::ErrorKind::InvalidData.into());
            }
            let file = self.directory.join(index.to_string()).join(name);
            if !file.symlink_metadata()?.is_file() { return Err(io::ErrorKind::NotFound.into()); }
            paths.push(file.to_string_lossy().into_owned());
        }
        Ok(paths)
    }

    pub fn schedule(&mut self) {
        self.manual |= self.retries >= MAX_RETRIES;
        self.ready = Some(Instant::now() + Duration::from_secs(3 << self.retries.min(MAX_RETRIES)));
    }

    pub fn due(&self) -> bool {
        !self.manual && self.ready.is_some_and(|time| Instant::now() >= time)
    }

    pub fn save(&self) -> io::Result<()> {
        let temporary = self.directory.join("job.tmp");
        fs::write(&temporary, serde_json::to_vec(self)?)?;
        fs::rename(temporary, self.directory.join("job.json"))
    }

    pub fn discard(&self) -> io::Result<()> {
        // Remove the retry authorization before deleting any large files.
        fs::remove_file(self.directory.join("job.json"))?;
        fs::remove_dir_all(&self.directory)
    }
}
