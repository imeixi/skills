<#
.SYNOPSIS
    F 盘家庭照片与视频自动化整理脚本（配套 family-photo-organizer Skill）
.DESCRIPTION
    按固化规则处理待整理中转池中的新照片/视频：
    1. 清理确认的微信缩略图与系统缓存残渣（自动去只读属性）
    2. 全盘精确去重（Size + 首/中/尾 64KB SHA-256），多余副本移入 99_待删隔离区（绝不直接删除）
    3. 识别带日期文件夹与“全部照片同一天（排除2000年）”文件夹，统一 YYYY-MM-DD_ 前缀移入 01_年度事件
    4. 保留命名多日相册移入 02_长期专题，散落影像按 EXIF/文件名/创建时间归入 03_按年月归档\YYYY\YYYY-MM
.EXAMPLE
    # 默认只读预演（DryRun），不改动任何文件：
    .\organize_photos.ps1 -SourceDir "F:\03_待整理中转池" -LibraryRoot "F:\"
.EXAMPLE
    # 正式执行：
    .\organize_photos.ps1 -SourceDir "F:\03_待整理中转池" -LibraryRoot "F:\" -Execute
#>
param(
    [string]$SourceDir = 'F:\03_待整理中转池',
    [string]$LibraryRoot = 'F:\',
    [switch]$Execute,
    [switch]$SkipGlobalDedup
)

$ErrorActionPreference = 'Stop'
$LibraryRoot = $LibraryRoot.TrimEnd('\') + '\'
$SourceDir = $SourceDir.TrimEnd('\')

if (-not (Test-Path -LiteralPath $SourceDir)) {
    Write-Host "[ERROR] 待整理目录不存在: $SourceDir" -ForegroundColor Red
    exit 1
}

$modeText = if ($Execute) { '正式执行 (EXECUTE)' } else { '只读预演 (DRY-RUN，不修改任何文件)' }
Write-Host "============================================================" -ForegroundColor Cyan
Write-Host " Family Photo Organizer | 模式: $modeText" -ForegroundColor Cyan
Write-Host " 待整理入口: $SourceDir | 影像库根目录: $LibraryRoot" -ForegroundColor Cyan
Write-Host "============================================================" -ForegroundColor Cyan

Add-Type -TypeDefinition @"
using System;
using System.IO;
using System.Text;
using System.Linq;
using System.Collections.Generic;
using System.Security.Cryptography;
using System.Text.RegularExpressions;

public class FamilyPhotoOrganizerEngine {
    static readonly Regex Md5NameRegex = new Regex(@"^[0-9a-f]{32}(\(\d+\))?$", RegexOptions.IgnoreCase | RegexOptions.Compiled);
    static readonly Regex CopyMarker = new Regex(@"(\(\d+\)|（\d+）|副本|\bcopy\b)", RegexOptions.IgnoreCase | RegexOptions.Compiled);
    static readonly Regex DateInFileRegex = new Regex(@"(?<!\d)(199\d|20[0-2]\d)[-_.]?(0[1-9]|1[0-2])[-_.]?(0[1-9]|[12]\d|3[01])(?!\d)", RegexOptions.Compiled);
    static readonly Regex UnixMsRegex = new Regex(@"(?:mmexport|wx_camera_|microMsg\.|share_|IMG|VID)?(1[3-8]\d{11})(?!\d)", RegexOptions.IgnoreCase | RegexOptions.Compiled);
    static readonly Regex FolderYmRegex = new Regex(@"\\(20[0-2]\d)-(0[1-9]|1[0-2])\\", RegexOptions.Compiled);

    static readonly Regex FolderFullDate = new Regex(@"^(20[0-2]\d)[\.\-_年]?(0?[1-9]|1[0-2])[\.\-_月]?(0?[1-9]|[12]\d|3[01])日?[\s\-_]*(.*)$", RegexOptions.Compiled);
    static readonly Regex FolderYearMonth = new Regex(@"^(20[0-2]\d)[\.\-_年]?(0?[1-9]|1[0-2])月?[\s\-_]*(.*)$", RegexOptions.Compiled);
    static readonly Regex FolderShortDate = new Regex(@"^(1\d|2[0-6])[\.\-年](0?[1-9]|1[0-2])[\.\-月]?(0?[1-9]|[12]\d|3[01])?日?[\s\-_]*(.*)$", RegexOptions.Compiled);

    static readonly HashSet<string> MediaExts = new HashSet<string>(StringComparer.OrdinalIgnoreCase) {
        ".jpg",".jpeg",".png",".heic",".webp",".gif",".bmp",".tif",".tiff",".nef",".dng",".raw",".cr2",
        ".mp4",".mov",".avi",".mkv",".wmv",".3gp",".3gpp",".mts",".m4v",".flv",".mpg",".mpeg"
    };

    static readonly HashSet<string> JunkExts = new HashSet<string>(StringComparer.OrdinalIgnoreCase) {
        ".thumbnail",".downloading",".emptyshow",".outside",".inside",".taobao_compv2",".result"
    };

    static readonly HashSet<string> RawContainerNames = new HashSet<string>(StringComparer.OrdinalIgnoreCase) {
        "DCIM","Camera","Pictures","Video","Videos","WeiXin","WeChat","MicroMsg","Download","Downloads",
        "Screenshots","VideoEditor","新建文件夹","正在导","微信视频","手机视频","手机备份","未上传"
    };

    static string CsvEsc(string s) {
        if (s == null) return "";
        if (s.Contains(",") || s.Contains("\"") || s.Contains("\n") || s.Contains("\r"))
            return "\"" + s.Replace("\"", "\"\"") + "\"";
        return s;
    }

    static string UniquePath(string destPath) {
        if (!File.Exists(destPath)) return destPath;
        string dir = Path.GetDirectoryName(destPath);
        string name = Path.GetFileNameWithoutExtension(destPath);
        string ext = Path.GetExtension(destPath);
        for (int i = 2; i < 100000; i++) {
            string cand = Path.Combine(dir, name + "_" + i + ext);
            if (!File.Exists(cand)) return cand;
        }
        return Path.Combine(dir, name + "_" + Guid.NewGuid().ToString("N").Substring(0, 6) + ext);
    }

    static void SafeDeleteFile(string path) {
        var attr = File.GetAttributes(path);
        if ((attr & FileAttributes.ReadOnly) != 0) {
            File.SetAttributes(path, attr & ~FileAttributes.ReadOnly);
        }
        File.Delete(path);
    }

    static bool IsWeChatThumbOrJunk(string fullPath) {
        string name = Path.GetFileName(fullPath);
        string ext = Path.GetExtension(fullPath).ToLowerInvariant();
        string baseName = Path.GetFileNameWithoutExtension(fullPath);

        // 1. PC WeChat Video\YYYY-MM\<32-char MD5>.jpg video cover thumbnail
        if ((ext == ".jpg" || ext == ".jpeg") &&
            fullPath.IndexOf(@"\Video\", StringComparison.OrdinalIgnoreCase) >= 0 &&
            Md5NameRegex.IsMatch(baseName)) {
            return true;
        }
        // 2. Explicit thumbnail & OS cache junk
        if (name.IndexOf("pic_thumb", StringComparison.OrdinalIgnoreCase) >= 0 ||
            name.IndexOf("_thumb.", StringComparison.OrdinalIgnoreCase) >= 0 ||
            name.StartsWith("._", StringComparison.Ordinal) ||
            name.Equals("Thumbs.db", StringComparison.OrdinalIgnoreCase) ||
            JunkExts.Contains(ext)) {
            return true;
        }
        return false;
    }

    static int ReadExact(FileStream fs, byte[] buf, int off, int count) {
        int tot = 0;
        while (tot < count) {
            int n = fs.Read(buf, off + tot, count - tot);
            if (n <= 0) break;
            tot += n;
        }
        return tot;
    }

    static string QuickHash(string path, long len) {
        try {
            using (var fs = new FileStream(path, FileMode.Open, FileAccess.Read, FileShare.ReadWrite | FileShare.Delete, 65536))
            using (var sha = SHA256.Create()) {
                if (len <= 196608) {
                    return BitConverter.ToString(sha.ComputeHash(fs)).Replace("-", "");
                }
                const int c = 65536;
                byte[] buf = new byte[c * 3];
                int r1 = ReadExact(fs, buf, 0, c);
                fs.Seek((len - c) / 2, SeekOrigin.Begin);
                int r2 = ReadExact(fs, buf, c, c);
                fs.Seek(len - c, SeekOrigin.Begin);
                int r3 = ReadExact(fs, buf, c * 2, c);
                return BitConverter.ToString(sha.ComputeHash(buf, 0, r1 + r2 + r3)).Replace("-", "");
            }
        } catch { return null; }
    }

    static ushort U16(byte[] b, int o, bool le) { return le ? (ushort)(b[o] | (b[o+1]<<8)) : (ushort)((b[o]<<8)|b[o+1]); }
    static uint U32(byte[] b, int o, bool le) { return le ? (uint)(b[o]|(b[o+1]<<8)|(b[o+2]<<16)|(b[o+3]<<24)) : (uint)((b[o]<<24)|(b[o+1]<<16)|(b[o+2]<<8)|b[o+3]); }

    static DateTime? ParseExifStr(byte[] b, int o, int c, int max) {
        if (o < 0 || c < 10 || o + c > max) return null;
        string s = Encoding.ASCII.GetString(b, o, Math.Min(c, 20)).Trim('\0',' ');
        if (s.Length >= 10 && s[4]==':' && s[7]==':') {
            int y,m,d;
            if (int.TryParse(s.Substring(0,4),out y) && int.TryParse(s.Substring(5,2),out m) && int.TryParse(s.Substring(8,2),out d)) {
                if (y>=1995 && y<=2027 && m>=1 && m<=12 && d>=1 && d<=31)
                    try { return new DateTime(y,m,Math.Min(d, DateTime.DaysInMonth(y,m))); } catch {}
            }
        }
        return null;
    }

    static DateTime? ReadExif(string path) {
        try {
            byte[] buf = new byte[65536];
            int read;
            using (var fs = new FileStream(path, FileMode.Open, FileAccess.Read, FileShare.ReadWrite | FileShare.Delete))
                read = fs.Read(buf, 0, buf.Length);
            if (read < 12 || buf[0] != 0xFF || buf[1] != 0xD8) return null;
            int pos = 2;
            while (pos + 4 < read) {
                if (buf[pos] != 0xFF) break;
                byte mk = buf[pos+1];
                if (mk == 0xDA || mk == 0xD9) break;
                if (mk == 0xFF) { pos++; continue; }
                int len = (buf[pos+2]<<8) | buf[pos+3];
                if (mk == 0xE1 && pos + 10 < read && buf[pos+4]=='E' && buf[pos+5]=='x' && buf[pos+6]=='i' && buf[pos+7]=='f') {
                    int t = pos + 10;
                    if (t + 8 > read) return null;
                    bool le = (buf[t]=='I' && buf[t+1]=='I');
                    if (!le && !(buf[t]=='M' && buf[t+1]=='M')) return null;
                    int ifd0 = t + (int)U32(buf, t+4, le);
                    if (ifd0 + 2 > read) return null;
                    DateTime? dt0132 = null; int exifIfd = -1;
                    ushort n = U16(buf, ifd0, le);
                    for (int i=0;i<n;i++) {
                        int e = ifd0 + 2 + i*12; if (e+12>read) break;
                        ushort tag = U16(buf, e, le); uint cnt = U32(buf, e+4, le); uint vo = U32(buf, e+8, le);
                        if (tag == 0x8769) exifIfd = t + (int)vo;
                        else if (tag == 0x0132 && cnt >= 10) dt0132 = ParseExifStr(buf, t+(int)vo, (int)cnt, read);
                    }
                    if (exifIfd > 0 && exifIfd + 2 <= read) {
                        DateTime? d1=null, d2=null;
                        ushort en = U16(buf, exifIfd, le);
                        for (int i=0;i<en;i++) {
                            int e = exifIfd + 2 + i*12; if (e+12>read) break;
                            ushort tag = U16(buf, e, le); uint cnt = U32(buf, e+4, le); uint vo = U32(buf, e+8, le);
                            if (tag == 0x9003 && cnt >= 10) d1 = ParseExifStr(buf, t+(int)vo, (int)cnt, read);
                            else if (tag == 0x9004 && cnt >= 10) d2 = ParseExifStr(buf, t+(int)vo, (int)cnt, read);
                        }
                        if (d1.HasValue) return d1;
                        if (d2.HasValue) return d2;
                    }
                    return dt0132;
                }
                pos += 2 + len;
            }
        } catch {}
        return null;
    }

    static Tuple<DateTime?, string> GetMediaDate(FileInfo fi) {
        string ext = fi.Extension.ToLowerInvariant();
        if (ext == ".jpg" || ext == ".jpeg") {
            var ex = ReadExif(fi.FullName);
            if (ex.HasValue) return Tuple.Create((DateTime?)ex.Value.Date, "EXIF");
        }
        var m = DateInFileRegex.Match(fi.Name);
        if (m.Success) {
            int y = int.Parse(m.Groups[1].Value), mo = int.Parse(m.Groups[2].Value), d = int.Parse(m.Groups[3].Value);
            try { return Tuple.Create((DateTime?)new DateTime(y, mo, Math.Min(d, DateTime.DaysInMonth(y, mo))), "FILENAME_DATE"); } catch {}
        }
        var u = UnixMsRegex.Match(fi.Name);
        if (u.Success) {
            long ms;
            if (long.TryParse(u.Groups[1].Value, out ms)) {
                try {
                    var dt = new DateTime(1970,1,1,0,0,0,DateTimeKind.Utc).AddMilliseconds(ms).AddHours(8);
                    if (dt.Year>=2010 && dt.Year<=2027) return Tuple.Create((DateTime?)dt.Date, "FILENAME_UNIXMS");
                } catch {}
            }
        }
        var md = FolderYmRegex.Match(fi.FullName);
        if (md.Success) {
            int y = int.Parse(md.Groups[1].Value), mo = int.Parse(md.Groups[2].Value);
            return Tuple.Create((DateTime?)new DateTime(y, mo, 1), "FOLDER_YM");
        }
        DateTime lw = fi.LastWriteTime; DateTime ct = fi.CreationTime;
        DateTime? best = null;
        if (lw.Year>=1995 && lw.Year<=2027) best = lw.Date;
        if (ct.Year>=1995 && ct.Year<=2027 && (!best.HasValue || ct.Date < best.Value)) best = ct.Date;
        return Tuple.Create(best, best.HasValue ? "FILE_TIME" : "UNKNOWN");
    }

    static List<string> EnumerateFilesSafe(string root, HashSet<string> skipTopDirs) {
        var list = new List<string>();
        var stack = new Stack<string>();
        stack.Push(root);
        while (stack.Count > 0) {
            string curr = stack.Pop();
            try {
                foreach (var d in Directory.EnumerateDirectories(curr)) {
                    if (skipTopDirs != null && curr.Equals(root, StringComparison.OrdinalIgnoreCase)) {
                        if (skipTopDirs.Contains(Path.GetFileName(d))) continue;
                    }
                    stack.Push(d);
                }
            } catch {}
            try {
                foreach (var f in Directory.EnumerateFiles(curr)) list.Add(f);
            } catch {}
        }
        return list;
    }

    static void RemoveEmptyDirs(string root) {
        if (!Directory.Exists(root)) return;
        foreach (var d in Directory.GetDirectories(root)) {
            RemoveEmptyDirs(d);
            try {
                if (!Directory.EnumerateFileSystemEntries(d).Any()) Directory.Delete(d, false);
            } catch {}
        }
    }

    static int GetPriority(string fullPath, string libRoot, string srcDir) {
        if (fullPath.StartsWith(libRoot + "01_年度事件\\", StringComparison.OrdinalIgnoreCase)) return 10;
        if (fullPath.StartsWith(libRoot + "02_长期专题\\【NEVER FORGET】\\", StringComparison.OrdinalIgnoreCase)) return 20;
        if (fullPath.StartsWith(libRoot + "02_长期专题\\", StringComparison.OrdinalIgnoreCase)) return 30;
        if (fullPath.StartsWith(libRoot + "03_按年月归档\\", StringComparison.OrdinalIgnoreCase)) return 40;
        if (fullPath.StartsWith(srcDir + "\\", StringComparison.OrdinalIgnoreCase)) return 100;
        return 80;
    }

    static Tuple<int, string> TryNormalizeDatedFolder(string name) {
        var m1 = FolderFullDate.Match(name);
        if (m1.Success) {
            int y = int.Parse(m1.Groups[1].Value), mo = int.Parse(m1.Groups[2].Value), d = int.Parse(m1.Groups[3].Value);
            string rest = m1.Groups[4].Value.Trim();
            if (y != 2000 && mo >= 1 && mo <= 12 && d >= 1 && d <= 31 && !string.IsNullOrEmpty(rest))
                return Tuple.Create(y, string.Format("{0:D4}-{1:D2}-{2:D2}_{3}", y, mo, d, rest));
        }
        var m2 = FolderYearMonth.Match(name);
        if (m2.Success) {
            int y = int.Parse(m2.Groups[1].Value), mo = int.Parse(m2.Groups[2].Value);
            string rest = m2.Groups[3].Value.Trim();
            if (y != 2000 && mo >= 1 && mo <= 12 && !string.IsNullOrEmpty(rest))
                return Tuple.Create(y, string.Format("{0:D4}-{1:D2}_{2}", y, mo, rest));
        }
        var m3 = FolderShortDate.Match(name);
        if (m3.Success) {
            int y = 2000 + int.Parse(m3.Groups[1].Value);
            int mo = int.Parse(m3.Groups[2].Value);
            string dStr = m3.Groups[3].Value;
            string rest = m3.Groups[4].Value.Trim();
            if (mo >= 1 && mo <= 12 && !string.IsNullOrEmpty(rest)) {
                if (!string.IsNullOrEmpty(dStr)) {
                    int d = int.Parse(dStr);
                    return Tuple.Create(y, string.Format("{0:D4}-{1:D2}-{2:D2}_{3}", y, mo, d, rest));
                }
                return Tuple.Create(y, string.Format("{0:D4}-{1:D2}_{2}", y, mo, rest));
            }
        }
        return null;
    }

    public static void Run(string srcDir, string libRoot, bool execute, bool skipGlobalDedup) {
        var sw = System.Diagnostics.Stopwatch.StartNew();
        string quarantineRoot = Path.Combine(libRoot, "99_待删隔离区");
        string runStamp = DateTime.Now.ToString("yyyyMMdd_HHmmss");
        string manifestPath = Path.Combine(quarantineRoot, "run_" + runStamp + "_manifest.csv");
        if (execute) Directory.CreateDirectory(quarantineRoot);

        StreamWriter writer = execute ? new StreamWriter(manifestPath, false, new UTF8Encoding(true)) : null;
        if (writer != null) writer.WriteLine("Action,OldPath,NewPath,Detail");

        long errors = 0;

        try {
            // === STEP 1: Scan staging files & clean WeChat thumbnails / junk ===
            var srcFiles = EnumerateFilesSafe(srcDir, null);
            Console.WriteLine(string.Format("\n[1/4] 扫描中转池: 共 {0:N0} 个文件", srcFiles.Count));

            long thumbCount = 0, thumbBytes = 0;
            var remainingSrc = new List<string>();
            foreach (var f in srcFiles) {
                if (IsWeChatThumbOrJunk(f)) {
                    long len = new FileInfo(f).Length;
                    thumbCount++; thumbBytes += len;
                    if (execute) {
                        try {
                            SafeDeleteFile(f);
                            writer.WriteLine(string.Format("DELETE_THUMB,{0},,wx_thumb_or_junk", CsvEsc(f)));
                        } catch { errors++; }
                    }
                } else {
                    remainingSrc.Add(f);
                }
            }
            Console.WriteLine(string.Format("  微信缩略图/缓存残渣 ({0}): {1:N0} 个 ({2:F2} MB)",
                execute ? "已删除" : "拟删除", thumbCount, thumbBytes / 1048576.0));

            // === STEP 2: Exact Deduplication against existing library & within staging ===
            long dupCount = 0, dupBytes = 0;
            var quarantinedSet = new HashSet<string>(StringComparer.OrdinalIgnoreCase);

            if (!skipGlobalDedup && remainingSrc.Count > 0) {
                var srcLengths = new HashSet<long>();
                var srcByLen = new Dictionary<long, List<FileInfo>>();
                foreach (var f in remainingSrc) {
                    var fi = new FileInfo(f);
                    if (fi.Length <= 0) continue;
                    srcLengths.Add(fi.Length);
                    List<FileInfo> lst;
                    if (!srcByLen.TryGetValue(fi.Length, out lst)) { lst = new List<FileInfo>(); srcByLen[fi.Length] = lst; }
                    lst.Add(fi);
                }

                // Index existing library files that match ANY staging file size (fast!)
                var skipDirs = new HashSet<string>(StringComparer.OrdinalIgnoreCase) {
                    "$RECYCLE.BIN","System Volume Information","99_待删隔离区","found.000","found.001","Recovery","family-photo-organizer"
                };
                var allLibFiles = EnumerateFilesSafe(libRoot, skipDirs);
                var candByLen = new Dictionary<long, List<FileInfo>>();
                foreach (var lf in allLibFiles) {
                    if (lf.StartsWith(srcDir + "\\", StringComparison.OrdinalIgnoreCase)) continue;
                    try {
                        var fi = new FileInfo(lf);
                        if (!srcLengths.Contains(fi.Length)) continue;
                        List<FileInfo> lst;
                        if (!candByLen.TryGetValue(fi.Length, out lst)) { lst = new List<FileInfo>(); candByLen[fi.Length] = lst; }
                        lst.Add(fi);
                    } catch {}
                }

                // Merge staging + matching library files per size
                var hashMap = new Dictionary<string, List<FileInfo>>();
                foreach (var kv in srcByLen) {
                    long len = kv.Key;
                    var group = new List<FileInfo>(kv.Value);
                    List<FileInfo> libMatches;
                    if (candByLen.TryGetValue(len, out libMatches)) group.AddRange(libMatches);
                    if (group.Count < 2) continue;

                    foreach (var fi in group) {
                        string qh = QuickHash(fi.FullName, len);
                        if (qh == null) continue;
                        string key = len.ToString() + ":" + qh;
                        List<FileInfo> hl;
                        if (!hashMap.TryGetValue(key, out hl)) { hl = new List<FileInfo>(); hashMap[key] = hl; }
                        hl.Add(fi);
                    }
                }

                foreach (var kv in hashMap) {
                    if (kv.Value.Count < 2) continue;
                    var ranked = kv.Value
                        .OrderBy(fi => GetPriority(fi.FullName, libRoot, srcDir))
                        .ThenBy(fi => CopyMarker.IsMatch(fi.Name) ? 1 : 0)
                        .ThenBy(fi => fi.FullName.Count(c => c == '\\'))
                        .ThenBy(fi => fi.FullName.Length)
                        .ThenBy(fi => fi.LastWriteTimeUtc)
                        .ToList();

                    var kept = ranked[0];
                    for (int i = 1; i < ranked.Count; i++) {
                        var dup = ranked[i];
                        // Only quarantine duplicates located inside staging (protect existing library during incremental runs)
                        if (!dup.FullName.StartsWith(srcDir + "\\", StringComparison.OrdinalIgnoreCase)) continue;
                        long dLen = dup.Length;
                        dupCount++; dupBytes += dLen;
                        quarantinedSet.Add(dup.FullName);
                        if (execute) {
                            try {
                                string rel = dup.FullName.Substring(libRoot.Length);
                                string qDest = UniquePath(Path.Combine(quarantineRoot, rel));
                                Directory.CreateDirectory(Path.GetDirectoryName(qDest));
                                File.Move(dup.FullName, qDest);
                                writer.WriteLine(string.Format("QUARANTINE_DUP,{0},{1},kept={2}", CsvEsc(dup.FullName), CsvEsc(qDest), CsvEsc(kept.FullName)));
                            } catch { errors++; }
                        }
                    }
                }
            }
            Console.WriteLine(string.Format("[2/4] 精确去重 ({0}): {1:N0} 个重复副本 ({2:F2} GB) -> 99_待删隔离区",
                execute ? "已移入隔离区" : "拟移入隔离区", dupCount, dupBytes / 1073741824.0));

            // === STEP 3: Named Subfolders in SourceDir (Dated / Same-Day!=2000 / Multi-Day Topic) ===
            Console.WriteLine("\n[3/4] 分析中转池内命名文件夹:");
            var processedFiles = new HashSet<string>(quarantinedSet, StringComparer.OrdinalIgnoreCase);
            var shortTripHints = new List<string>();
            int datedMoved = 0, sameDayMoved = 0, topicMoved = 0, skip2000 = 0;

            foreach (var dir in Directory.GetDirectories(srcDir).OrderBy(x => x)) {
                string name = Path.GetFileName(dir);
                if (RawContainerNames.Contains(name)) continue; // Leave raw dumps for Step 4 date sorting

                var dirFiles = EnumerateFilesSafe(dir, null)
                    .Where(f => !processedFiles.Contains(f) && !IsWeChatThumbOrJunk(f))
                    .Select(f => new FileInfo(f))
                    .ToList();
                if (dirFiles.Count == 0) continue;

                var mediaFiles = dirFiles.Where(fi => MediaExts.Contains(fi.Extension)).ToList();
                var dates = mediaFiles.Select(fi => GetMediaDate(fi).Item1).Where(d => d.HasValue).Select(d => d.Value).Distinct().OrderBy(d => d).ToList();
                bool isYear2000Only = (dates.Count == 1 && dates[0].Year == 2000);

                string targetDir = null;
                string actionTag = null;

                var norm = TryNormalizeDatedFolder(name);
                if (norm != null) {
                    targetDir = Path.Combine(libRoot, "01_年度事件", norm.Item1.ToString(), norm.Item2);
                    actionTag = "DATED_EVENT";
                    datedMoved++;
                } else if (dates.Count == 1 && !isYear2000Only) {
                    DateTime d = dates[0];
                    targetDir = Path.Combine(libRoot, "01_年度事件", d.Year.ToString(), d.ToString("yyyy-MM-dd") + "_" + name);
                    actionTag = "SAMEDAY_EVENT";
                    sameDayMoved++;
                } else {
                    if (isYear2000Only) skip2000++;
                    else if (dates.Count >= 2 && dates.Count <= 4 && (dates.Last() - dates.First()).TotalDays <= 5) {
                        shortTripHints.Add(string.Format("  [短期出游提示] {0} ({1}..{2}, {3}张)", name, dates.First().ToString("yyyy-MM-dd"), dates.Last().ToString("yyyy-MM-dd"), mediaFiles.Count));
                    }
                    targetDir = Path.Combine(libRoot, "02_长期专题", name);
                    actionTag = isYear2000Only ? "TOPIC_SKIP2000" : "MULTI_DAY_TOPIC";
                    topicMoved++;
                }

                Console.WriteLine(string.Format("  [{0}] {1} -> {2} ({3} files)", actionTag, name, targetDir, dirFiles.Count));
                foreach (var fi in dirFiles) {
                    processedFiles.Add(fi.FullName);
                    if (execute) {
                        try {
                            string rel = fi.FullName.Substring(dir.Length).TrimStart('\\');
                            string destFile = UniquePath(Path.Combine(targetDir, rel));
                            Directory.CreateDirectory(Path.GetDirectoryName(destFile));
                            File.Move(fi.FullName, destFile);
                            writer.WriteLine(string.Format("{0},{1},{2},", actionTag, CsvEsc(fi.FullName), CsvEsc(destFile)));
                        } catch { errors++; }
                    }
                }
            }
            if (shortTripHints.Count > 0) {
                Console.WriteLine("  --- 检测到以下 2-4 天短途出游（按规则暂归入 02_长期专题，可按需手动移入年度事件）---");
                foreach (var h in shortTripHints) Console.WriteLine(h);
            }

            // === STEP 4: Sort remaining loose / raw-dump files by date into 03_按年月归档\YYYY\YYYY-MM\ ===
            long sortedMedia = 0, sortedBytes = 0, sortedNonMedia = 0;
            var yearDist = new Dictionary<string, int>();
            string archiveRoot = Path.Combine(libRoot, "03_按年月归档");

            foreach (var f in remainingSrc) {
                if (processedFiles.Contains(f)) continue;
                try {
                    var fi = new FileInfo(f);
                    long fLen = fi.Length; // Read BEFORE File.Move!
                    string ext = fi.Extension.ToLowerInvariant();
                    string destDir;
                    string reason;

                    if (!MediaExts.Contains(ext)) {
                        destDir = Path.Combine(archiveRoot, "_非影像文件");
                        reason = "NON_MEDIA";
                        sortedNonMedia++;
                    } else {
                        var dtInfo = GetMediaDate(fi);
                        if (dtInfo.Item1.HasValue) {
                            var dt = dtInfo.Item1.Value;
                            string yr = dt.ToString("yyyy");
                            destDir = Path.Combine(archiveRoot, yr, dt.ToString("yyyy-MM"));
                            int yc; yearDist.TryGetValue(yr, out yc); yearDist[yr] = yc + 1;
                        } else {
                            destDir = Path.Combine(archiveRoot, "_未知日期");
                            int yc; yearDist.TryGetValue("_未知日期", out yc); yearDist["_未知日期"] = yc + 1;
                        }
                        reason = dtInfo.Item2;
                        sortedMedia++;
                        sortedBytes += fLen;
                    }

                    if (execute) {
                        Directory.CreateDirectory(destDir);
                        string destFile = UniquePath(Path.Combine(destDir, fi.Name));
                        File.Move(fi.FullName, destFile);
                        writer.WriteLine(string.Format("SORT_BY_DATE,{0},{1},{2}", CsvEsc(fi.FullName), CsvEsc(destFile), reason));
                    }
                } catch { errors++; }
            }

            if (execute) RemoveEmptyDirs(srcDir);

            Console.WriteLine(string.Format("\n[4/4] 散落影像按年月归档 ({0}): {1:N0} 个影像 ({2:F2} GB) | 非影像文档: {3:N0} 个",
                execute ? "已完成" : "拟归档", sortedMedia, sortedBytes / 1073741824.0, sortedNonMedia));
            foreach (var kv in yearDist.OrderBy(x => x.Key)) {
                Console.WriteLine(string.Format("  {0,-10}: {1,6:N0} files", kv.Key, kv.Value));
            }
            Console.WriteLine(string.Format("\n=== 结束 ({0:F1}s) | 错误数: {1} ===", sw.Elapsed.TotalSeconds, errors));
            if (execute) Console.WriteLine("还原清单已保存: " + manifestPath);
        } finally {
            if (writer != null) writer.Dispose();
        }
    }
}
"@

[FamilyPhotoOrganizerEngine]::Run($SourceDir, $LibraryRoot, [bool]$Execute, [bool]$SkipGlobalDedup)
