using ProGPU.Text;

namespace LeXtudio.Fonts;

/// <summary>
/// Maple Mono CN, a monospaced font with Simplified and Traditional Chinese and Japanese glyphs; register it with <c>isFallback: true</c> behind a Latin coding font.
/// Faces are read on first use from the files this package copies to <c>data/fonts/MapleMonoCN</c>.
/// </summary>
public static class MapleMonoCNFontFamily
{
    private static readonly FontFileFamily s_family = new(FamilyName, "MapleMonoCN", "MapleMono-CN-{0}.ttf");

    /// <summary>The family name the faces are registered under.</summary>
    public const string FamilyName = "Maple Mono CN";

    /// <summary>
    /// Gets or sets the directory holding the font files; defaults to <c>data/fonts/MapleMonoCN</c> under
    /// <see cref="AppContext.BaseDirectory"/>. Set it before the first face is loaded.
    /// </summary>
    public static string Directory
    {
        get => s_family.Directory;
        set => s_family.Directory = value;
    }

    /// <summary>Gets the Regular face.</summary>
    public static TtfFont Regular => s_family.GetFont(400, FontSlant.Upright);

    /// <summary>Gets the Bold face.</summary>
    public static TtfFont Bold => s_family.GetFont(700, FontSlant.Upright);

    /// <summary>Gets the Italic face.</summary>
    public static TtfFont Italic => s_family.GetFont(400, FontSlant.Italic);

    /// <summary>Gets the Bold Italic face.</summary>
    public static TtfFont BoldItalic => s_family.GetFont(700, FontSlant.Italic);

    /// <summary>Gets the closest of the four faces for a weight and slant.</summary>
    public static TtfFont GetFont(int weight = 400, FontSlant slant = FontSlant.Upright) => s_family.GetFont(weight, slant);

    /// <summary>
    /// Registers the four faces with a font manager (the shared one by default) without reading them.
    /// </summary>
    public static void RegisterFonts(FontManager? manager = null, bool isFallback = false) =>
        s_family.RegisterFonts(manager, isFallback);
}
