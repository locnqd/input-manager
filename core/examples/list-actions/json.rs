//! A small JSON reader, enough for this tool. It keeps the project free of
//! outside packages. The app itself uses the reader of the system.

#[derive(Debug, Clone, PartialEq)]
pub enum Json {
    Null,
    Bool(bool),
    Number(f64),
    Text(String),
    List(Vec<Json>),
    Object(Vec<(String, Json)>),
}

impl Json {
    pub fn parse(text: &str) -> Result<Json, String> {
        let mut reader = Reader { rest: text };
        let value = reader.value()?;
        reader.skip_space();
        if reader.rest.is_empty() {
            Ok(value)
        } else {
            Err(reader.unexpected())
        }
    }

    pub fn number(&self) -> Result<f64, String> {
        if let Json::Number(n) = self {
            Ok(*n)
        } else {
            Err(format!("not a number: {self:?}"))
        }
    }

    pub fn text(&self) -> Result<&str, String> {
        if let Json::Text(t) = self {
            Ok(t)
        } else {
            Err(format!("not a text: {self:?}"))
        }
    }

    pub fn list(&self) -> Result<&[Json], String> {
        if let Json::List(l) = self {
            Ok(l)
        } else {
            Err(format!("not a list: {self:?}"))
        }
    }

    pub fn fields(&self) -> Result<&[(String, Json)], String> {
        if let Json::Object(o) = self {
            Ok(o)
        } else {
            Err(format!("not an object: {self:?}"))
        }
    }

    pub fn field(&self, name: &str) -> Result<&Json, String> {
        let field = self.fields()?.iter().find(|(n, _)| n == name);
        field
            .map(|(_, value)| value)
            .ok_or_else(|| format!("{name} is missing"))
    }
}

struct Reader<'a> {
    rest: &'a str,
}

impl Reader<'_> {
    fn value(&mut self) -> Result<Json, String> {
        self.skip_space();
        for (word, value) in [
            ("null", Json::Null),
            ("true", Json::Bool(true)),
            ("false", Json::Bool(false)),
        ] {
            if self.take(word) {
                return Ok(value);
            }
        }
        match self.rest.chars().next() {
            Some('"') => self.text().map(Json::Text),
            Some('[') => self.items("[", "]", Self::value).map(Json::List),
            Some('{') => self.items("{", "}", Self::field).map(Json::Object),
            _ => self.number(),
        }
    }

    fn field(&mut self) -> Result<(String, Json), String> {
        self.skip_space();
        let name = self.text()?;
        self.skip_space();
        self.expect(":")?;
        Ok((name, self.value()?))
    }

    /// Items with commas between them, from `open` to `close`.
    fn items<T>(
        &mut self,
        open: &str,
        close: &str,
        item: fn(&mut Self) -> Result<T, String>,
    ) -> Result<Vec<T>, String> {
        self.expect(open)?;
        let mut items = Vec::new();
        self.skip_space();
        if self.take(close) {
            return Ok(items);
        }
        loop {
            items.push(item(self)?);
            self.skip_space();
            if self.take(close) {
                return Ok(items);
            }
            self.expect(",")?;
        }
    }

    fn number(&mut self) -> Result<Json, String> {
        let belongs = |c: char| c.is_ascii_digit() || "+-.eE".contains(c);
        let end = self.rest.find(|c| !belongs(c)).unwrap_or(self.rest.len());
        let number = self.rest[..end].parse().map_err(|_| self.unexpected())?;
        self.rest = &self.rest[end..];
        Ok(Json::Number(number))
    }

    fn text(&mut self) -> Result<String, String> {
        self.expect("\"")?;
        let mut text = String::new();
        let mut chars = self.rest.char_indices();
        while let Some((at, c)) = chars.next() {
            match c {
                '"' => {
                    self.rest = &self.rest[at + 1..];
                    return Ok(text);
                }
                '\\' => match chars.next() {
                    Some((_, 'n')) => text.push('\n'),
                    Some((_, 't')) => text.push('\t'),
                    Some((_, c @ ('"' | '\\' | '/'))) => text.push(c),
                    _ => return Err("this kind of \\ is not supported".into()),
                },
                c => text.push(c),
            }
        }
        Err("a text does not end".into())
    }

    fn skip_space(&mut self) {
        self.rest = self.rest.trim_start();
    }

    fn take(&mut self, word: &str) -> bool {
        let rest = self.rest.strip_prefix(word);
        self.rest = rest.unwrap_or(self.rest);
        rest.is_some()
    }

    fn expect(&mut self, word: &str) -> Result<(), String> {
        if self.take(word) {
            Ok(())
        } else {
            Err(self.unexpected())
        }
    }

    fn unexpected(&self) -> String {
        let next: String = self.rest.chars().take(20).collect();
        format!("cannot read this here: {next:?}")
    }
}
