# Kopiert die Vorlagen aus "Skript" bzw. "Labor" dieses Master-Repos in die
# passenden Unterverzeichnisse aller Geschwister-Ordner (= Kurse), z.B.:
#
#   ../SOTE2/SOTE2_lecture  <- Skript
#   ../SOTE2/SOTE2_lab      <- Labor
#   ../SOTE2/SOTE2_exam     <- Labor
#
# Welche Vorlage verwendet wird, ergibt sich aus dem Namen des Unterverzeichnisses
# (zerlegt an "_" bzw. "-", Gross-/Kleinschreibung egal), siehe TEMPLATE_FOR_TOKEN.
#
# Aufruf:
#   python copy_to_repos.py            -> kopiert
#   python copy_to_repos.py --dry-run  -> zeigt nur an, was kopiert wuerde

import argparse
import os
import re
import shutil

# Namensbestandteil des Kurs-Unterverzeichnisses -> Vorlagen-Ordner im Master-Repo
TEMPLATE_FOR_TOKEN = {
    'lecture': 'Skript',
    'skript': 'Skript',
    'lab': 'Labor',
    'labor': 'Labor',
    'exam': 'Labor',
}

folders_to_copy = ['build', 'templates', 'modules/aboutme', 'modules/_includes', '.vscode']

# kursspezifische Dateien (Titel, Sprache, ...): werden nur angelegt, wenn sie
# im Kurs noch fehlen, aber nie ueberschrieben
KEEP_IF_EXISTS = {'variables_lecture.asciidoc'}

# gesammelte Warnungen (nicht kopierte Dateien), werden am Ende nochmals ausgegeben
skipped_files: list[tuple[str, str]] = []


def warn_not_copied(src: str, dst: str, dry_run: bool) -> None:
    verb = "wuerde NICHT kopiert" if dry_run else "wurde NICHT kopiert"
    print(f"    WARNUNG: {dst} existiert bereits (kursspezifisch) und {verb}.")
    print(f"             Aenderungen in {src} ggf. manuell uebernehmen!")
    skipped_files.append((src, dst))

src_base_path = os.path.dirname(os.path.abspath(__file__))
parent_dir = os.path.abspath(os.path.join(src_base_path, '..'))


def detect_template(dir_name):
    """Liefert 'Skript' oder 'Labor' passend zum Verzeichnisnamen, sonst None.
    Beispiele: 'SOTE2_lecture' -> Skript, 'SOTE2_lab' -> Labor,
    'SOTE2_exam' -> Labor, 'Skript' -> Skript, 'SOMD_projects' -> None"""
    tokens = [t.lower() for t in re.split(r'[_\-\s]+', dir_name) if t]
    templates = {TEMPLATE_FOR_TOKEN[t] for t in tokens if t in TEMPLATE_FOR_TOKEN}
    if len(templates) == 1:
        return templates.pop()
    return None  # nichts erkannt oder mehrdeutig


def make_copy_function(name):
    """Liefert eine Kopierfunktion fuer copytree, die in tasks.json
    den Platzhalter [LECTURE_NAME] durch `name` ersetzt."""
    def copy_with_replace(src: str, dst: str, *, follow_symlinks: bool = True) -> str:
        if os.path.basename(src) in KEEP_IF_EXISTS and os.path.exists(dst):
            warn_not_copied(src, dst, dry_run=False)
            return dst
        if os.path.basename(src) == 'tasks.json':
            with open(src, 'r', encoding='utf-8') as f:
                content = f.read()
            content = content.replace('[LECTURE_NAME]', name)
            with open(dst, 'w', encoding='utf-8') as f:
                f.write(content)
            print(f"    [LECTURE_NAME] in {dst} durch '{name}' ersetzt")
            return dst
        return shutil.copy2(src, dst, follow_symlinks=follow_symlinks)
    return copy_with_replace


def copy_template(template, target_dir, lecture_name, dry_run):
    for folder in folders_to_copy:
        src_path = os.path.join(src_base_path, template, folder)
        target_path = os.path.join(target_dir, folder)
        if not os.path.exists(src_path):
            continue
        print(f"  {template}/{folder} -> {target_path}")
        if dry_run:
            for root, _, files in os.walk(src_path):
                for f in files:
                    src = os.path.join(root, f)
                    dst = os.path.join(target_path, os.path.relpath(src, src_path))
                    if f in KEEP_IF_EXISTS and os.path.exists(dst):
                        warn_not_copied(src, dst, dry_run=True)
            continue
        shutil.copytree(
            src_path,
            target_path,
            dirs_exist_ok=True,
            copy_function=make_copy_function(lecture_name),
        )


def main():
    parser = argparse.ArgumentParser(description="Vorlagen aus dem Master-Repo in alle Kurse kopieren")
    parser.add_argument('--dry-run', action='store_true', help="nur anzeigen, nichts kopieren")
    args = parser.parse_args()

    if args.dry_run:
        print("*** DRY RUN - es wird nichts kopiert ***")
    print(f"Suche Kurs-Ordner in {parent_dir} ...")

    count = 0
    for sibling in sorted(os.listdir(parent_dir)):
        sibling_path = os.path.join(parent_dir, sibling)
        if not os.path.isdir(sibling_path) or sibling == os.path.basename(src_base_path):
            continue

        for sub in sorted(os.listdir(sibling_path)):
            target_dir = os.path.join(sibling_path, sub)
            if not os.path.isdir(target_dir):
                continue
            template = detect_template(sub)
            if template is None:
                continue
            print(f"\n{sibling}/{sub}  <-  {template}")
            copy_template(template, target_dir, sibling, args.dry_run)
            count += 1

    print(f"\n{count} Kurs-Verzeichnisse {'gefunden' if args.dry_run else 'aktualisiert'}.")

    if skipped_files:
        print("\n" + "=" * 70)
        print(f"WARNUNG: {len(skipped_files)} Datei(en) {'wuerden' if args.dry_run else 'wurden'} NICHT kopiert,")
        print("weil sie im Kurs bereits existieren (kursspezifisch).")
        print("Bitte pruefen, ob Aenderungen aus dem Master manuell uebernommen werden muessen:")
        for src, dst in skipped_files:
            print(f"  - {dst}")
            print(f"      (Master: {src})")
        print("=" * 70)


if __name__ == '__main__':
    main()
