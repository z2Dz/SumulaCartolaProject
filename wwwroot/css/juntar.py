"""Junta app.css e todos os @import em app.bundle.css (um arquivo só, sem @import).
O deploy (.github/workflows/deploy.yml) roda isto antes de publicar e troca o app.css pelo app.bundle.css no index.html:
o navegador baixa 1 arquivo em vez de 67 (antes ele só descobria os 66 depois de baixar o app.css).
Os url(...) de cada arquivo são reescritos para continuar valendo a partir da pasta css/.
Uso: python3 juntar.py   (de qualquer pasta)"""
import posixpath, re, pathlib

base = pathlib.Path(__file__).parent

def ajustar_urls(texto, arquivo):
    pasta = posixpath.dirname(arquivo)
    def trocar(m):
        aspas, alvo = m.group(1), m.group(2)
        if re.match(r"^(data:|https?:|/|#)", alvo) or not pasta:
            return m.group(0)
        return f"url({aspas}{posixpath.normpath(posixpath.join(pasta, alvo))}{aspas})"
    return re.sub(r"url\(\s*(['\"]?)([^'\")]+)\1\s*\)", trocar, texto)

lista = re.findall(r'@import url\("(.+?)"\)', (base / "app.css").read_text(encoding="utf-8"))
partes = []
for arquivo in lista:
    texto = (base / arquivo).read_text(encoding="utf-8-sig")
    if "@import" in texto:
        raise SystemExit(f"{arquivo} tem @import: junte à mão ou tire o @import")
    partes.append(f"/* ===== {arquivo} ===== */\n" + ajustar_urls(texto, arquivo))
(base / "app.bundle.css").write_text("\n".join(partes), encoding="utf-8")
print("app.bundle.css gerado com", len(lista), "arquivos")
