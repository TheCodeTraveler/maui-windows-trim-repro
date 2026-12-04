# maui-windows-trim-repro

With `PublishTrimmed` on Windows, ILLink removes the property getters of MAUI's `ItemTemplateContext` and `GroupTemplateContext`, which WinUI reads by reflection (`{Binding}`). `CarouselView` and the legacy `CollectionView` then never realize a templated item. No trim warning names either type. The legacy configuration publishes with no warning at all; the default configuration's warnings come from CollectionView2 drag and drop and also appear in the workaround leg (CI asserts that no warning names either type, and that the legacy publish has no IL warning).

CI: https://github.com/TheCodeTraveler/maui-windows-trim-repro/actions/runs/47255508472 (green = every configuration behaved as listed)
Upstream issue: https://github.com/dotnet/maui/issues/41238

## Reproduce

On Windows x64 with the SDK in `global.json` (11.0.100) and `dotnet workload install maui`:

```powershell
pwsh scripts/run-leg.ps1 -Leg bug-legacy
```

The script deletes old output, publishes, runs the app (120 s timeout) and asserts the result. CI runs the same script once per phase (`-Phase Build`, `Run`, `Assert`) and logs the SDK, workload and assembly versions it used.

Observed (CarouselView loops, so 3 items give 8 templates when working): `"carousel": 0`, `"collection": 0`, and `itemTemplateContextProperties` lists only `Item`.
Expected (and what `-Leg control-legacy`, the same build without trimming, gives): items realized, all 7 properties kept.

## Versions

`Microsoft.Maui.Controls` 11.0.10, Microsoft.WindowsAppSDK 2.5.1, .NET SDK 11.0.100 (workload set 11.0.100.1), `net11.0-windows10.0.19041.0`, unpackaged, self-contained, `win-x64`, `TrimMode=full`, Windows Server 2025 runner. The defect is unchanged on maui `main`.

## Legs

The app shows a `CarouselView`, a `CollectionView` and a grouped `CollectionView`, each with a code-only `ItemTemplate` that counts its invocations. After 10 s it writes `results.json` and exits. `scripts/assert-results.ps1` checks the file against the leg; a missing file or `"ran": false` fails the leg.

| Leg | Build | Must show |
|---|---|---|
| `control` | no trimming | items realized, 7 + 3 properties kept |
| `control-legacy` | no trimming, `UseWindowsCollectionView2Handler=false` | items realized, 7 + 3 properties kept |
| `bug-default` | `TrimMode=full`, default handlers | carousel 0; `Item` kept, `FormsDataTemplate`, `Container`, `MauiContext` removed; `CollectionView` realized, because CollectionView2 (the default) binds without reflection |
| `bug-legacy` | `TrimMode=full`, `UseWindowsCollectionView2Handler=false` | carousel, collection and grouped 0; `Item` kept, `FormsDataTemplate`, `Container`, `MauiContext` and `GroupTemplateContext.Items` removed |
| `fix-default`, `fix-legacy` | as the bug legs, plus `Workaround.cs` | items realized, all properties kept |

CarouselView always uses the legacy handler on Windows, so it fails in the default MAUI 11 configuration. The workflow is green only when both bug legs show the bug and the control and fix legs are clean; each leg's job summary table lists expected against observed. `TrimMode=partial` is not tested.

## Root cause

- `ItemsViewStyles.xaml` binds `ItemTemplateContext` members by name (`FormsDataTemplate`, `Item`, ...); `ShellStyles.xaml` does the same for `SearchHandler`.
- WinUI resolves them through CsWinRT `ICustomPropertyProvider`, which calls `GetType().GetProperty(name)` under an IL2075 suppression, so ILLink sees no use and drops the getters.
- Neither type has `DynamicallyAccessedMembers`, `DynamicDependency` or a descriptor.

## Fix

Recommended in MAUI: keep the properties, for example `[DynamicDependency(DynamicallyAccessedMemberTypes.PublicProperties, typeof(ItemTemplateContext))]` (and the same for `GroupTemplateContext`) where the templates are applied. App authors can apply the same attributes today: see `Workaround.cs`, shown by the fix legs.

## License

MIT, see `LICENSE`.
