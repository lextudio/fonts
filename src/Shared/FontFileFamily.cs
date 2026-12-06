using ProGPU.Text;

namespace LeXtudio.Fonts;

/// <summary>
/// The four faces (Regular, Bold, Italic, BoldItalic) of one family, loaded on first use from the files the
/// package copies to <c>data/fonts/&lt;Family&gt;</c> next to the application.
/// </summary>
internal sealed class FontFileFamily
{
    private readonly (string Style, FontStyleRequest Request, Lazy<TtfFont> Font)[] _faces;
    private string _directory;
    private int _loaded;

    public FontFileFamily(string familyName, string directoryName, string fileNamePattern)
    {
        FamilyName = familyName;
        _directory = Path.Combine(AppContext.BaseDirectory, "data", "fonts", directoryName);
        _faces =
        [
            Face("Regular", 400, FontSlant.Upright),
            Face("Bold", 700, FontSlant.Upright),
            Face("Italic", 400, FontSlant.Italic),
            Face("BoldItalic", 700, FontSlant.Italic),
        ];

        (string, FontStyleRequest, Lazy<TtfFont>) Face(string style, int weight, FontSlant slant) =>
            (style, new FontStyleRequest(weight, 5, slant), new Lazy<TtfFont>(
                () => Load(string.Format(System.Globalization.CultureInfo.InvariantCulture, fileNamePattern, style)),
                LazyThreadSafetyMode.ExecutionAndPublication));
    }

    public string FamilyName { get; }

    public string Directory
    {
        get => Volatile.Read(ref _directory);
        set
        {
            ArgumentException.ThrowIfNullOrWhiteSpace(value);
            if (Volatile.Read(ref _loaded) != 0)
            {
                throw new InvalidOperationException(
                    $"The {FamilyName} font directory must be set before the first face is loaded.");
            }

            Volatile.Write(ref _directory, value);
        }
    }

    public TtfFont GetFont(int weight, FontSlant slant)
    {
        int normalizedWeight = Math.Clamp(weight, 1, 1000);
        var best = _faces[0];
        int bestDistance = int.MaxValue;
        foreach (var face in _faces)
        {
            int distance = Math.Abs(face.Request.Weight - normalizedWeight) + (face.Request.Slant == slant ? 0 : 10_000);
            if (distance < bestDistance)
            {
                best = face;
                bestDistance = distance;
            }
        }

        return best.Font.Value;
    }

    public void RegisterFonts(FontManager? manager, bool isFallback)
    {
        manager ??= FontManager.Default;
        foreach (var face in _faces)
        {
            manager.RegisterFont(FamilyName, face.Font, face.Request, isFallback);
        }
    }

    private TtfFont Load(string fileName)
    {
        Volatile.Write(ref _loaded, 1);
        string path = Path.Combine(Directory, fileName);
        if (!File.Exists(path))
        {
            throw new FileNotFoundException(
                $"{FamilyName} font file not found. The package copies it to data/fonts next to the application; " +
                "set the family's Directory property if the files live elsewhere.", path);
        }

        return new TtfFont(path);
    }
}
