// LarpScanMax - the program (window + progress bar). The "jobs" are PcScan.ps1 and NetScan.ps1, embedded as resources.
// Written in C# 5 so it builds with the compiler that ships with Windows (no installs needed).

using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.Drawing;
using System.Globalization;
using System.IO;
using System.Management;
using System.Reflection;
using System.Runtime.InteropServices;
using System.Threading;
using System.Windows.Forms;

// File properties that Windows shows on hover and in Properties > Details. All version numbers come
// from Program.Version, so bumping that one line updates the exe's version too (no more 0.0.0.0).
[assembly: AssemblyTitle("LarpScanMax")]
[assembly: AssemblyDescription("LarpScanMax - PC health and home network scanner")]
[assembly: AssemblyProduct("LarpScanMax")]
[assembly: AssemblyCompany("Jared Shively")]
[assembly: AssemblyCopyright("Copyright (c) 2026 Jared Shively. MIT License.")]
[assembly: AssemblyVersion(LarpScanMax.Program.Version)]
[assembly: AssemblyFileVersion(LarpScanMax.Program.Version)]
[assembly: AssemblyInformationalVersion(LarpScanMax.Program.Version)]

namespace LarpScanMax
{
    static class Program
    {
        public const string Version = "0.2.9.3";

        // The app icon (icon.ico, embedded by Build-LarpScanMax.ps1). Null if the build had none.
        public static Icon AppIcon(int size)
        {
            try
            {
                using (Stream s = Assembly.GetExecutingAssembly().GetManifestResourceStream("icon.ico"))
                {
                    if (s == null) { return null; }
                    return size > 0 ? new Icon(s, size, size) : new Icon(s);
                }
            }
            catch { return null; }
        }

        // Show an "Are you 18 or older?" Yes/No box first. Set to false to turn it off.
        static readonly bool RequireAgeConfirm = false;

        [STAThread]
        static void Main(string[] args)
        {
            Application.EnableVisualStyles();
            Application.SetCompatibleTextRenderingDefault(false);

            if (RequireAgeConfirm)
            {
                DialogResult r = MessageBox.Show("Are you 18 years of age or older?", "LarpScanMax",
                    MessageBoxButtons.YesNo, MessageBoxIcon.Question);
                if (r != DialogResult.Yes) { return; }
            }

            Application.Run(new MainForm(args));
        }
    }

    // A custom-drawn, look-only terminal. It is not a text box, so it cannot take focus,
    // be clicked, scrolled or selected, and it cannot make Windows beep.
    class TerminalView : Control
    {
        List<TermLine> lines = new List<TermLine>();
        Font termFont = new Font("Consolas", 9);
        int charW;
        int lineH;

        public TerminalView()
        {
            SetStyle(ControlStyles.UserPaint | ControlStyles.AllPaintingInWmPaint |
                     ControlStyles.OptimizedDoubleBuffer | ControlStyles.ResizeRedraw, true);
            SetStyle(ControlStyles.Selectable, false);
            TabStop = false;
            BackColor = Color.FromArgb(255, 242, 248);
            Cursor = Cursors.Default;
            Size m = TextRenderer.MeasureText("MMMMMMMMMM", termFont, new Size(1000, 100), TextFormatFlags.NoPadding);
            charW = Math.Max(1, m.Width / 10);
            lineH = termFont.Height;
        }

        public void AddLine(string text, Color c)
        {
            lines.Add(new TermLine(text, c));
            if (lines.Count > 300) { lines.RemoveRange(0, 100); }
            Invalidate();
        }

        protected override void OnPaint(PaintEventArgs e)
        {
            Graphics g = e.Graphics;
            g.Clear(BackColor);
            int cols = Math.Max(10, (Width - 10) / charW);
            int rows = Math.Max(1, (Height - 4) / lineH);

            // build the visible (wrapped) lines, newest first
            List<TermLine> vis = new List<TermLine>();
            for (int i = lines.Count - 1; i >= 0 && vis.Count < rows; i--)
            {
                string t = lines[i].Text;
                List<string> parts = new List<string>();
                if (t.Length == 0) { parts.Add(""); }
                for (int p = 0; p < t.Length; p += cols)
                {
                    parts.Add(t.Substring(p, Math.Min(cols, t.Length - p)));
                }
                for (int k = parts.Count - 1; k >= 0 && vis.Count < rows; k--)
                {
                    vis.Add(new TermLine(parts[k], lines[i].Color));
                }
            }

            for (int n = 0; n < vis.Count; n++)
            {
                int y = Height - 3 - lineH * (n + 1);
                TextRenderer.DrawText(g, vis[n].Text, termFont, new Point(5, y), vis[n].Color, TextFormatFlags.NoPadding);
            }
            using (Pen pen = new Pen(Color.FromArgb(240, 150, 190)))
            {
                g.DrawRectangle(pen, 0, 0, Width - 1, Height - 1);
            }
        }
    }

    // A flat progress bar drawn in the accent color
    class AccentBar : Control
    {
        int val;
        public Color Fill = Color.DodgerBlue;

        public int Value
        {
            get { return val; }
            set
            {
                int v = Math.Max(0, Math.Min(1000, value));
                if (v != val) { val = v; Invalidate(); }
            }
        }

        public AccentBar()
        {
            SetStyle(ControlStyles.UserPaint | ControlStyles.AllPaintingInWmPaint |
                     ControlStyles.OptimizedDoubleBuffer | ControlStyles.ResizeRedraw, true);
            SetStyle(ControlStyles.Selectable, false);
            TabStop = false;
        }

        protected override void OnPaint(PaintEventArgs e)
        {
            Graphics g = e.Graphics;
            g.Clear(Color.FromArgb(252, 228, 240));
            int w = (int)((Width - 2) * (val / 1000.0));
            if (w > 0)
            {
                using (SolidBrush b = new SolidBrush(Fill)) { g.FillRectangle(b, 1, 1, w, Height - 2); }
            }
            using (Pen p = new Pen(Color.FromArgb(240, 150, 190))) { g.DrawRectangle(p, 0, 0, Width - 1, Height - 1); }
        }
    }

    // Pink "digital rain" drawn behind the admin-needed message
    class MatrixRain : Control
    {
        const string Glyphs = "0123456789ABCDEF$#%&*+=<>/\\|{}[]?!";
        static readonly Color RainBg = Color.FromArgb(255, 242, 248);
        Font rainFont = new Font("Consolas", 10, FontStyle.Bold);
        Random rnd = new Random();
        System.Windows.Forms.Timer tick = new System.Windows.Forms.Timer();
        int charW, lineH, cols, rows;
        float[] head;
        float[] speed;
        int[] trail;
        char[,] cells;

        public MatrixRain()
        {
            SetStyle(ControlStyles.UserPaint | ControlStyles.AllPaintingInWmPaint |
                     ControlStyles.OptimizedDoubleBuffer | ControlStyles.ResizeRedraw, true);
            SetStyle(ControlStyles.Selectable, false);
            TabStop = false;
            BackColor = RainBg;
            Size m = TextRenderer.MeasureText("MMMMMMMMMM", rainFont, new Size(1000, 100), TextFormatFlags.NoPadding);
            charW = Math.Max(8, m.Width / 10 + 4);
            lineH = rainFont.Height;
            tick.Interval = 70;
            tick.Tick += delegate { Step(); };
        }

        protected override void OnCreateControl() { base.OnCreateControl(); Setup(); tick.Start(); }
        protected override void OnResize(EventArgs e) { base.OnResize(e); Setup(); }
        protected override void Dispose(bool disposing) { if (disposing) { tick.Stop(); tick.Dispose(); rainFont.Dispose(); } base.Dispose(disposing); }

        void Setup()
        {
            cols = Math.Max(1, Width / charW + 1);
            rows = Math.Max(1, Height / lineH + 1);
            head = new float[cols]; speed = new float[cols]; trail = new int[cols];
            cells = new char[cols, rows];
            for (int c = 0; c < cols; c++)
            {
                head[c] = rnd.Next(-rows, rows);
                speed[c] = 0.35f + (float)rnd.NextDouble() * 0.6f;
                trail[c] = 6 + rnd.Next(12);
                for (int r = 0; r < rows; r++) { cells[c, r] = Glyphs[rnd.Next(Glyphs.Length)]; }
            }
        }

        void Step()
        {
            if (head == null) { return; }
            for (int c = 0; c < cols; c++)
            {
                head[c] += speed[c];
                if (head[c] - trail[c] > rows) { head[c] = -rnd.Next(2, rows / 2 + 3); speed[c] = 0.35f + (float)rnd.NextDouble() * 0.6f; trail[c] = 6 + rnd.Next(12); }
                if (rnd.Next(4) == 0) { cells[c, rnd.Next(rows)] = Glyphs[rnd.Next(Glyphs.Length)]; }
            }
            Invalidate();
        }

        protected override void OnPaint(PaintEventArgs e)
        {
            Graphics g = e.Graphics;
            g.Clear(BackColor);
            if (head == null) { return; }
            for (int c = 0; c < cols; c++)
            {
                int h = (int)head[c];
                for (int k = 0; k <= trail[c]; k++)
                {
                    int r = h - k;
                    if (r < 0 || r >= rows) { continue; }
                    // brightest at the head, fading toward the background along the trail
                    double f = 1.0 - (double)k / (trail[c] + 1);
                    Color col = k == 0 ? Color.FromArgb(214, 20, 120)
                        : Color.FromArgb((int)(255 - (255 - 233) * f), (int)(242 - (242 - 30) * f), (int)(248 - (248 - 140) * f));
                    TextRenderer.DrawText(g, cells[c, r].ToString(), rainFont, new Point(c * charW, r * lineH), col, TextFormatFlags.NoPadding);
                }
            }
        }
    }

    // Shown on top of the main window when the app was started without administrator rights
    class AdminNeededForm : Form
    {
        static readonly Color Accent = Color.FromArgb(233, 30, 140);
        static readonly Color Ink = Color.FromArgb(55, 45, 60);
        string[] startArgs;
        Label lblNote;

        public AdminNeededForm(string[] args)
        {
            startArgs = args;
            Text = "LarpScanMax";
            Icon ai = Program.AppIcon(0);
            if (ai != null) { Icon = ai; }
            FormBorderStyle = FormBorderStyle.None;
            StartPosition = FormStartPosition.CenterParent;
            ShowInTaskbar = false;
            ClientSize = new Size(560, 330);
            BackColor = Accent;            // shows as a 2 px pink frame around the rain
            Padding = new Padding(2);
            KeyPreview = true;
            KeyDown += delegate(object s, KeyEventArgs e) { if (e.KeyCode == Keys.Escape) { Application.Exit(); } };

            MatrixRain rain = new MatrixRain();
            rain.Dock = DockStyle.Fill;
            Controls.Add(rain);

            // the message board in the middle
            Panel board = new Panel();
            board.Size = new Size(400, 200);
            board.Location = new Point((ClientSize.Width - board.Width) / 2, (ClientSize.Height - board.Height) / 2);
            board.BackColor = Color.White;
            board.Paint += delegate(object s, PaintEventArgs e)
            {
                using (Pen p = new Pen(Accent, 2)) { e.Graphics.DrawRectangle(p, 1, 1, board.Width - 3, board.Height - 3); }
            };
            rain.Controls.Add(board);

            // the flame mascot's face, left of the title
            Icon face = Program.AppIcon(48);
            int titleX = 10;
            if (face != null)
            {
                PictureBox picFace = new PictureBox();
                picFace.SetBounds(30, 8, 40, 40);
                picFace.SizeMode = PictureBoxSizeMode.Zoom;
                picFace.BackColor = Color.White;
                picFace.Image = face.ToBitmap();
                board.Controls.Add(picFace);
                titleX = 74;
            }

            Label title = new Label();
            title.Text = "ADMIN ACCESS REQUIRED";
            title.Font = new Font("Segoe UI", 14, FontStyle.Bold);
            title.ForeColor = Accent;
            title.TextAlign = face != null ? ContentAlignment.MiddleLeft : ContentAlignment.MiddleCenter;
            title.SetBounds(titleX, 12, 390 - titleX, 36);
            board.Controls.Add(title);

            Label msg = new Label();
            msg.Text = "LarpScanMax needs to run as administrator to work. Without it, Windows blocks most of the checks and the report would be wrong.";
            msg.Font = new Font("Segoe UI", 10);
            msg.ForeColor = Ink;
            msg.TextAlign = ContentAlignment.MiddleCenter;
            msg.SetBounds(20, 50, 360, 64);
            board.Controls.Add(msg);

            lblNote = new Label();
            lblNote.Font = new Font("Segoe UI", 9);
            lblNote.ForeColor = Accent;
            lblNote.TextAlign = ContentAlignment.MiddleCenter;
            lblNote.SetBounds(10, 114, 380, 20);
            board.Controls.Add(lblNote);

            Button restart = MakeButton("Restart as admin", 50);
            restart.Click += delegate { RestartAsAdmin(); };
            board.Controls.Add(restart);
            Button close = MakeButton("Close", 220);
            close.Click += delegate { Application.Exit(); };
            board.Controls.Add(close);
            AcceptButton = restart;
        }

        Button MakeButton(string text, int x)
        {
            Button b = new Button();
            b.Text = text;
            b.SetBounds(x, 144, 130, 34);
            b.Font = new Font("Segoe UI", 10, FontStyle.Bold);
            b.FlatStyle = FlatStyle.Flat;
            b.BackColor = Color.White;
            b.ForeColor = Accent;
            b.FlatAppearance.BorderColor = Accent;
            b.FlatAppearance.BorderSize = 1;
            return b;
        }

        void RestartAsAdmin()
        {
            try
            {
                ProcessStartInfo psi = new ProcessStartInfo(Application.ExecutablePath);
                List<string> quoted = new List<string>();
                foreach (string a in startArgs) { quoted.Add("\"" + a.Replace("\"", "") + "\""); }
                psi.Arguments = string.Join(" ", quoted.ToArray());
                psi.UseShellExecute = true;
                psi.Verb = "runas";            // shows the Windows administrator prompt
                Process.Start(psi);
                Application.Exit();
            }
            catch (System.ComponentModel.Win32Exception)
            {
                lblNote.Text = "The Windows prompt was cancelled. Click Yes on it to continue.";
            }
            catch (Exception ex)
            {
                lblNote.Text = "Could not restart: " + ex.Message;
            }
        }

        public static bool IsAdmin()
        {
            try
            {
                System.Security.Principal.WindowsPrincipal pr = new System.Security.Principal.WindowsPrincipal(System.Security.Principal.WindowsIdentity.GetCurrent());
                return pr.IsInRole(System.Security.Principal.WindowsBuiltInRole.Administrator);
            }
            catch { return true; }    // if the check itself fails, do not block the app
        }
    }

    class Job
    {
        public string Name;       // for the terminal
        public string Resource;   // embedded script name
        public bool IsPc;
        public double Base;       // where this job starts on the overall bar (0-100)
        public double Span;       // how much of the bar it covers
        public string OutDir;
    }

    class TermLine
    {
        public string Text;
        public Color Color;
        public TermLine(string t, Color c) { Text = t; Color = c; }
    }

    class MainForm : Form
    {

        // ---- controls ----
        PictureBox pic;
        AccentBar bar;
        Label lblPct;
        Label lblElapsed;
        Label lblStatus;
        Label lblIntro;
        Button btn;
        RichTextBox rtb;
        TerminalView term;
        System.Windows.Forms.Timer timer;
        MemoryStream artStream;
        string[] scanGifs = new string[0];
        string lastGif = "";
        DateTime nextGifAt;
        bool skipDl;
        bool successShown;
        bool defaultFull;
        Panel pnlMode;
        Panel pnlType;
        RadioButton rbQuick;
        RadioButton rbFull;
        MemoryStream logoStream;

        RadioButton rbPc;
        Label lblName;
        TextBox txtName;
        string reportName = "";
        RadioButton rbNet;
        RadioButton rbBoth;

        // ---- state ----
        string switches = "";       // passed to the PC job only
        bool quick;
        int mode = 2;               // 0 = PC health, 1 = home network, 2 = both
        List<Job> jobs = new List<Job>();
        int jobIndex;
        bool jobDone;
        DateTime jobStarted;
        string reportPath = "";
        Process worker;
        string workDir;
        string progressFile;
        Stopwatch sw = new Stopwatch();
        double target;
        double shown;
        bool started;
        bool done;
        bool crashed;
        bool uiFinal;
        bool hasCloseAt;
        bool haveLogo;
        DateTime closeAt;

        // terminal feed
        Random rnd = new Random();
        Queue<TermLine> pending = new Queue<TermLine>();
        int linesSinceWarn;
        int nextWarnAt = 30;
        string lastLine = "";
        string prompt;

        static readonly Color Bg = Color.White;
        static Color Accent = Color.FromArgb(233, 30, 140);       // pink
        static Color TermGreen = Color.FromArgb(214, 20, 120);    // terminal text color (deep pink)
        static readonly Color Gray = Color.FromArgb(125, 115, 130);
        static readonly Color Ink = Color.FromArgb(55, 45, 60);   // main text on white
        static readonly Color TermRed = Color.FromArgb(200, 25, 45);

        // ------------------------------------------------------------ fake hacker text
        static readonly string Blocks = new string('\u2588', 10);

        static readonly string[] HackerLines = new string[] {
            "bypassing firewall node 0x7fa3...",
            "decrypting classified kernel payload...",
            "injecting packets into quantum socket...",
            "spoofing MAC address through darknet relay...",
            "compiling exploit chain: [" + Blocks + "] 100%",
            "compiling obelisk cannon matrix algorithm: [" + Blocks + "] 100%",
            "accessing mainframe...",
            "routing through 12784 proxychains...",
            "mounting encrypted cyberdeck volume...",
            "running encryption proxy through cybertruck",
            "uploading worm to server...",
            "cracking sudo password with AI Hacker Agent...",
            "HACKING.....................",
            "scanning asshole parameters and dimensions...",
            "uploading HACK Payload into the buttplug...",
            "using Google Chrome for privacy",
            "backdooring Google Chrome telemetry and hacking it",
            "syncing aura with google-chrome-stable",
            "Routing dildo-payload through the cloud quantum computer network connected to the relay server obelisk",
            "routing DNS through the secure tunnel and putting it through the shell script and ip logger",
            "mounting the rootkit into the operating system and central controlling unit of the motherboard of the corporated mainframe server rack",
            "deploying tracking countermeasures to remain anonymous",
            "DDOSING the main panopticon surveillance patriarchial web of selecter modules being loaded into the deck",
            "Jacking into jackie from cyberpunk 2077's buthhole and relaying it through the proxy module and larpy package manager",
            "ACCESS GRANTED",
            "TRACE SPOOFED",
            "MAINFRAME BREACHED",
            "ENCRYPTION DEFEATED BY INJECTION SUITE HACKER TOOLKIT MODULE",
            "root@mainframe:/blacksite# ./hacker_mode",
            "SELECT * FROM secrets WHERE clearance='lain';",
            "curling payload from http://hacker-module-obelisk-cannon.larp",
            "sudo touch rootkit",
            "ssh root@mainframe -p 31337",
            "executing low orbit ion cannon",
            "export HACKING_LEVEL_UNLOCKED=9999",
            "iptables -A LAIN -j MODULEDDOSKILLER",
            "nmap -sV -O 127.0.0.1 --ddos-and-take-out-network --aggressive-mode"
        };

        static readonly string[] WarningLines = new string[] {
            "!!! WARNING: COUNTER-HACKER DETECTED - IDENTITY: AIDEN PIERCE !!!",
            "!!! COUNTERMEASURE DETECTION ALGORITHM FAILED - YOUR LOCATION IS COMPROMISED !!!",
            "!!! FIREWALL STATUS: ATTEMPTED BREACH FROM SURVEILLANCE BRANCH OF THE PANOPTICON !!!",
            "!!! VIRUS FOUND IN YOUR OWN MAINFRAME... REMOVING AND DEPLOYING COUNTERMEASURES NOW !!!",
            "!!! GOVERNMENT TRACE ATTEMPTED ON CURRENT LOCATION !!!",
            "!!! CYBER POLICE TRACE REVERSED AND TROJAN UPLOADED TO THEIR MOTHERBOARD !!!",
            "!!! LARP LIMIT REACHED... RESOURCES DEPLETING FROM TOO MUCH CRINGE, ABORT HACK NOW !!!"
        };

        // Real-looking Linux/Kali opsec and hardening commands (display only; nothing here is ever run)
        static readonly string[] OpsecCommands = new string[] {
            "sudo apt update && sudo apt full-upgrade -y",
            "sudo systemctl start tor",
            "sudo systemctl status tor --no-pager",
            "curl --socks5-hostname 127.0.0.1:9050 https://check.torproject.org/api/ip",
            "proxychains4 curl ifconfig.me",
            "torsocks curl -s https://check.torproject.org | grep -i congratulations",
            "tor-resolve example.com",
            "sudo macchanger -r eth0",
            "sudo macchanger -s eth0",
            "sudo ip link set eth0 down",
            "sudo ip link set eth0 up",
            "sudo hostnamectl set-hostname ghost-node",
            "sudo ufw default deny incoming",
            "sudo ufw default allow outgoing",
            "sudo ufw enable",
            "sudo ufw status verbose",
            "sudo iptables -L -n -v",
            "sudo nft list ruleset",
            "sudo ss -tulpn",
            "sudo netstat -antp",
            "sudo lsof -i -P -n",
            "sudo tcpdump -i eth0 -n -c 100",
            "sudo nmap -sS -Pn -T2 --top-ports 100 127.0.0.1",
            "nmap -sV --version-light localhost",
            "sudo lynis audit system",
            "sudo rkhunter --update",
            "sudo rkhunter --check --sk",
            "sudo chkrootkit",
            "sudo freshclam",
            "sudo clamscan -r --bell -i /home",
            "sudo aide --init",
            "sudo aide --check",
            "sudo fail2ban-client status",
            "sudo fail2ban-client status sshd",
            "sudo systemctl disable --now avahi-daemon",
            "sudo systemctl disable --now cups",
            "sudo systemctl disable --now bluetooth",
            "sudo systemctl list-unit-files --state=enabled",
            "sudo systemctl list-timers",
            "sudo journalctl -p 3 -xb --no-pager",
            "sudo journalctl -u ssh --since \"1 hour ago\"",
            "sudo tail -f /var/log/auth.log",
            "sudo grep \"Failed password\" /var/log/auth.log | tail -20",
            "last -a | head -20",
            "lastb | head -20",
            "who -a",
            "w",
            "sudo auditctl -l",
            "sudo auditctl -e 1",
            "sudo systemctl status auditd --no-pager",
            "ausearch -m USER_LOGIN -ts today",
            "sudo chage -l $USER",
            "sudo cryptsetup luksDump /dev/sdb1",
            "sudo cryptsetup luksOpen /dev/sdb1 vault",
            "sudo mount /dev/mapper/vault /mnt/vault",
            "sudo umount /mnt/vault",
            "sudo cryptsetup luksClose vault",
            "sudo veracrypt --text --mount vault.hc /mnt/vault",
            "gpg --full-generate-key",
            "gpg --list-secret-keys --keyid-format LONG",
            "gpg --armor --export hacker@larp.net",
            "gpg --encrypt --recipient hacker@larp.net payload.tar",
            "gpg --verify release.tar.gz.sig",
            "sha256sum -c SHA256SUMS",
            "openssl rand -hex 32",
            "openssl s_client -connect localhost:443 </dev/null",
            "ssh-keygen -t ed25519 -a 100 -C \"larpscan\"",
            "ssh-add -l",
            "ssh -o StrictHostKeyChecking=yes -i ~/.ssh/id_ed25519 user@bastion",
            "sudo sed -i 's/^#PasswordAuthentication yes/PasswordAuthentication no/' /etc/ssh/sshd_config",
            "sudo sshd -t",
            "sudo systemctl restart ssh",
            "wg genkey | tee privatekey | wg pubkey > publickey",
            "sudo wg-quick up wg0",
            "sudo wg show",
            "sudo openvpn --config client.ovpn --daemon",
            "resolvectl status",
            "sudo systemctl enable --now dnscrypt-proxy",
            "dig +short TXT o-o.myaddr.l.google.com @ns1.google.com",
            "dig +dnssec larp.net",
            "cat /etc/resolv.conf",
            "nmcli device status",
            "nmcli connection show",
            "history -c && history -w",
            "unset HISTFILE",
            "shred -u ~/old_notes.txt",
            "bleachbit --clean system.cache system.tmp",
            "exiftool -all= -overwrite_original photo.jpg",
            "mat2 --inplace document.pdf",
            "keepassxc-cli ls vault.kdbx",
            "sudo find / -perm -4000 -type f 2>/dev/null",
            "sudo find /etc -writable -type f 2>/dev/null",
            "getcap -r / 2>/dev/null",
            "sudo dmesg | tail -20",
            "cat /proc/sys/kernel/randomize_va_space",
            "sudo sysctl -w net.ipv4.conf.all.rp_filter=1",
            "sudo sysctl -w net.ipv4.icmp_echo_ignore_all=1",
            "sudo sysctl -w net.ipv4.tcp_syncookies=1",
            "sudo sysctl --system",
            "sudo apparmor_status",
            "sudo aa-enforce /etc/apparmor.d/*",
            "sudo ps auxf",
            "top -bn1 | head -15",
            "crontab -l",
            "sudo ls -la /etc/cron.d",
            "sudo timedatectl set-timezone UTC",
            "sudo hwclock --systohc"
        };

        string[] startArgs;

        public MainForm(string[] args)
        {
            startArgs = args;
            // Switches: -FullScan (preselect the full PC scan) and -SkipDownloads
            foreach (string a in args)
            {
                string x = a.Trim().TrimStart('-', '/').ToLowerInvariant();
                if (x == "fullscan" || x == "full") { defaultFull = true; }
                else if (x == "skipdownloads") { skipDl = true; }
            }
            prompt = "root@kali:~# ";

            Text = "LarpScanMax v" + Program.Version;
            StartPosition = FormStartPosition.CenterScreen;
            FormBorderStyle = FormBorderStyle.FixedDialog;
            MaximizeBox = false;
            ClientSize = new Size(1000, 650);
            BackColor = Bg;
            Icon ai = Program.AppIcon(0);
            if (ai != null) { Icon = ai; }
            else { try { Icon = Icon.ExtractAssociatedIcon(Application.ExecutablePath); } catch { } }

            // ---- top row, left: your icon / logo picture ----
            try
            {
                Stream ls = Assembly.GetExecutingAssembly().GetManifestResourceStream("icon.png");
                if (ls == null) { ls = Assembly.GetExecutingAssembly().GetManifestResourceStream("logo.png"); }
                if (ls != null)
                {
                    logoStream = new MemoryStream();
                    ls.CopyTo(logoStream);
                    ls.Close();
                    logoStream.Position = 0;
                    Image logoImg = Image.FromStream(logoStream);
                    int lh = (int)Math.Min(205.0, Math.Max(40.0, 205.0 * logoImg.Height / logoImg.Width));
                    PictureBox picLogo = new PictureBox();
                    picLogo.Location = new Point(10, 10);
                    picLogo.Size = new Size(205, lh);
                    picLogo.SizeMode = PictureBoxSizeMode.Zoom;
                    picLogo.BackColor = Bg;
                    picLogo.Image = logoImg;
                    Controls.Add(picLogo);
                    haveLogo = true;
                }
            }
            catch { haveLogo = false; }

            // ---- top row, middle: fastfetch-style system info ----
            rtb = new RichTextBox();
            rtb.Location = new Point(230, 10);
            rtb.Size = new Size(760, 212);
            rtb.BackColor = Bg;
            rtb.BorderStyle = BorderStyle.None;
            rtb.ReadOnly = true;
            rtb.TabStop = false;
            rtb.ScrollBars = RichTextBoxScrollBars.None;
            rtb.Cursor = Cursors.Default;
            rtb.Font = new Font("Consolas", 10);
            Controls.Add(rtb);
            DrawHeader();
            AddRtf(rtb, "Gathering system info...\n", Gray, false);

            // ---- art: one wide box. sleepy.gif while picking, random scan GIFs during the scan ----
            pic = new PictureBox();
            pic.Location = new Point(222, 225);
            pic.Size = new Size(555, 180);
            pic.SizeMode = PictureBoxSizeMode.Zoom;
            pic.BackColor = Bg;
            Controls.Add(pic);

            List<string> found = new List<string>();
            foreach (string rn in Assembly.GetExecutingAssembly().GetManifestResourceNames())
            {
                if (rn.StartsWith("scan_")) { found.Add(rn); }
            }
            scanGifs = found.ToArray();
            ShowGif("sleepy.gif");
            if (pic.Image == null)
            {
                Label ph = new Label();
                ph.Location = new Point(222, 290);
                ph.Size = new Size(555, 50);
                ph.Text = "LarpScanMax";
                ph.Font = new Font("Segoe UI", 22, FontStyle.Bold);
                ph.ForeColor = Accent;
                ph.TextAlign = ContentAlignment.MiddleCenter;
                Controls.Add(ph);
            }

            // ---- bottom, full width: elapsed + percent, progress bar, fake hacker terminal ----
            lblElapsed = new Label();
            lblElapsed.Location = new Point(250, 410);
            lblElapsed.Size = new Size(500, 26);
            lblElapsed.Font = new Font("Consolas", 12, FontStyle.Bold);
            lblElapsed.ForeColor = Accent;
            lblElapsed.TextAlign = ContentAlignment.MiddleCenter;
            lblElapsed.Text = "Elapsed  --:--:--";
            Controls.Add(lblElapsed);

            lblPct = new Label();
            lblPct.Location = new Point(790, 406);
            lblPct.Size = new Size(200, 32);
            lblPct.Text = "0%";
            lblPct.Font = new Font("Segoe UI", 16, FontStyle.Bold);
            lblPct.ForeColor = Ink;
            lblPct.TextAlign = ContentAlignment.MiddleRight;
            Controls.Add(lblPct);

            bar = new AccentBar();
            bar.Fill = Accent;
            bar.Location = new Point(10, 442);
            bar.Size = new Size(980, 22);
            Controls.Add(bar);

            // Before the scan starts: instructions. After it starts: the fake hacker terminal.
            lblIntro = new Label();
            lblIntro.Location = new Point(10, 532);
            lblIntro.Size = new Size(980, 56);
            lblIntro.Font = new Font("Segoe UI", 10);
            lblIntro.ForeColor = Ink;
            lblIntro.TextAlign = ContentAlignment.MiddleCenter;
            Controls.Add(lblIntro);

            pnlMode = new Panel();
            pnlMode.Location = new Point(10, 470);
            pnlMode.Size = new Size(980, 28);
            pnlMode.BackColor = Bg;
            Controls.Add(pnlMode);
            rbPc = MakeRadio(pnlMode, "PC health + malware", 130, 240);
            rbNet = MakeRadio(pnlMode, "Home network", 390, 200);
            rbBoth = MakeRadio(pnlMode, "Both (recommended)", 620, 240);
            rbBoth.Checked = true;

            pnlType = new Panel();
            pnlType.Location = new Point(10, 500);
            pnlType.Size = new Size(980, 28);
            pnlType.BackColor = Bg;
            Controls.Add(pnlType);
            Label lblType = new Label();
            lblType.Text = "PC scan:";
            lblType.Location = new Point(190, 3);
            lblType.Size = new Size(100, 22);
            lblType.Font = new Font("Segoe UI", 10);
            lblType.ForeColor = Gray;
            pnlType.Controls.Add(lblType);
            rbQuick = MakeRadio(pnlType, "Quick (about 5-30 min)", 290, 250);
            rbFull = MakeRadio(pnlType, "Full (1 to 4 hours)", 560, 220);
            if (defaultFull) { rbFull.Checked = true; } else { rbQuick.Checked = true; }
            UpdateIntro();

            term = new TerminalView();
            term.Location = new Point(10, 472);
            term.Size = new Size(980, 116);
            term.Visible = false;
            Controls.Add(term);

            lblStatus = new Label();
            lblStatus.Location = new Point(10, 592);
            lblStatus.Size = new Size(980, 20);
            lblStatus.Font = new Font("Segoe UI", 9);
            lblStatus.ForeColor = Ink;
            lblStatus.TextAlign = ContentAlignment.MiddleCenter;
            Controls.Add(lblStatus);

            btn = new Button();
            btn.Text = "Run scan";
            btn.Size = new Size(140, 32);
            btn.Location = new Point(430, 612);
            btn.Font = new Font("Segoe UI", 10, FontStyle.Bold);
            btn.FlatStyle = FlatStyle.Flat;
            btn.BackColor = Color.White;
            btn.ForeColor = Accent;
            btn.FlatAppearance.BorderColor = Accent;
            btn.FlatAppearance.BorderSize = 1;
            btn.Click += OnButtonClick;
            Controls.Add(btn);

            // The person's name goes in the report file name, so several reports are easy to tell apart
            lblName = new Label();
            lblName.Text = "Your name:";
            lblName.Location = new Point(160, 617);
            lblName.Size = new Size(90, 22);
            lblName.Font = new Font("Segoe UI", 10);
            lblName.ForeColor = Gray;
            lblName.TextAlign = ContentAlignment.MiddleRight;
            Controls.Add(lblName);
            txtName = new TextBox();
            txtName.Location = new Point(254, 616);
            txtName.Size = new Size(166, 24);
            txtName.Font = new Font("Segoe UI", 10);
            txtName.MaxLength = 30;
            Controls.Add(txtName);
            AcceptButton = btn;     // Enter in the name box starts the scan

            timer = new System.Windows.Forms.Timer();
            timer.Interval = 200;     // about 5 terminal lines per second
            timer.Tick += OnTick;

            Shown += OnShown;
            FormClosing += OnFormClosing;
            FormClosed += OnFormClosed;
        }

        RadioButton MakeRadio(Panel parent, string text, int x, int width)
        {
            RadioButton r = new RadioButton();
            r.Text = text;
            r.Location = new Point(x, 1);
            r.Size = new Size(width, 26);
            r.Font = new Font("Segoe UI", 10, FontStyle.Bold);
            r.ForeColor = Accent;
            r.BackColor = Bg;
            r.CheckedChanged += delegate { UpdateIntro(); };
            parent.Controls.Add(r);
            return r;
        }

        void UpdateIntro()
        {
            if (rbPc == null || rbNet == null || rbBoth == null || rbQuick == null || rbFull == null || pnlType == null || lblIntro == null) { return; }
            quick = rbQuick.Checked;
            string pcTime = quick ? "5 to 30 minutes" : "1 to 4 hours";
            string what;
            if (rbPc.Checked) { mode = 0; what = "Checks this PC's health and scans it for malware. It takes about " + pcTime + ". Keep the PC plugged in."; }
            else if (rbNet.Checked) { mode = 1; what = "Scans your home network: devices, open ports, Wi-Fi security and the router. About 5 to 10 minutes."; }
            else { mode = 2; what = "Scans this PC for malware and health problems, then your home network. It takes about " + pcTime + " plus 10 minutes. Keep the PC plugged in."; }
            pnlType.Visible = (mode != 1);
            lblIntro.Text = what + "\r\nWhen it finishes, one report file is saved to your Desktop. Your files are not read or uploaded.";
        }

        // ------------------------------------------------------------ art (GIFs)
        void ShowGif(string resource)
        {
            try
            {
                Stream gs = Assembly.GetExecutingAssembly().GetManifestResourceStream(resource);
                if (gs == null) { return; }
                MemoryStream ms = new MemoryStream();
                gs.CopyTo(ms);
                gs.Close();
                ms.Position = 0;
                Image oldImg = pic.Image;
                MemoryStream oldStream = artStream;
                pic.Image = Image.FromStream(ms);      // animated GIFs play on their own
                artStream = ms;
                if (oldImg != null) { oldImg.Dispose(); }
                if (oldStream != null) { oldStream.Dispose(); }
            }
            catch { }
        }

        void NextScanGif()
        {
            if (scanGifs.Length == 0) { return; }
            string pick = scanGifs[rnd.Next(scanGifs.Length)];
            if (scanGifs.Length > 1)
            {
                int guard = 0;
                while (pick == lastGif && guard++ < 20) { pick = scanGifs[rnd.Next(scanGifs.Length)]; }
            }
            lastGif = pick;
            ShowGif(pick);
        }

        // ------------------------------------------------------------ system panel
        static void AddRtf(RichTextBox box, string t, Color c, bool bold)
        {
            box.SelectionStart = box.TextLength;
            box.SelectionLength = 0;
            box.SelectionColor = c;
            box.SelectionFont = new Font("Consolas", box.Font.Size, bold ? FontStyle.Bold : FontStyle.Regular);
            box.AppendText(t);
        }

        // Finds the blue in the logo (falls back to any strong color, then to a default blue)
        static Color SampleAccent(Image img)
        {
            Color fallback = Color.FromArgb(60, 140, 255);
            try
            {
                using (Bitmap bmp = new Bitmap(img, new Size(64, 64)))
                {
                    for (int pass = 0; pass < 2; pass++)
                    {
                        double r = 0, g = 0, b = 0, wsum = 0;
                        for (int y = 0; y < 64; y++)
                        {
                            for (int x = 0; x < 64; x++)
                            {
                                Color c = bmp.GetPixel(x, y);
                                if (c.A < 128) continue;
                                float sat = c.GetSaturation();
                                float lum = c.GetBrightness();
                                if (sat < 0.35f || lum < 0.2f || lum > 0.9f) continue;
                                float hue = c.GetHue();
                                if (pass == 0 && (hue < 170f || hue > 270f)) continue;   // first try blues only
                                r += c.R * sat; g += c.G * sat; b += c.B * sat; wsum += sat;
                            }
                        }
                        if (wsum > 0)
                        {
                            double rr = r / wsum, gg = g / wsum, bb = b / wsum;
                            double bright = (0.299 * rr + 0.587 * gg + 0.114 * bb) / 255.0;
                            if (bright < 0.45)   // lighten dark blues so they read well on black
                            {
                                rr += (255 - rr) * 0.3; gg += (255 - gg) * 0.3; bb += (255 - bb) * 0.3;
                            }
                            return Color.FromArgb((int)rr, (int)gg, (int)bb);
                        }
                    }
                }
            }
            catch { }
            return fallback;
        }

        void DrawHeader()
        {
            if (haveLogo) { return; }   // your logo picture is shown instead
            AddRtf(rtb, "LARPSCANMAX\n\n", Accent, true);
        }

        void OnShown(object sender, EventArgs e)
        {
            // Started without administrator rights (for example from a plain PowerShell window):
            // block the app with the admin-needed window right away
            if (!AdminNeededForm.IsAdmin())
            {
                btn.Enabled = false;
                BeginInvoke((MethodInvoker)delegate
                {
                    using (AdminNeededForm f = new AdminNeededForm(startArgs)) { f.ShowDialog(this); }
                    if (!IsDisposed) { Close(); }
                });
            }
            Thread t = new Thread(delegate()
            {
                List<string[]> rows = null;
                try { rows = GatherInfo(); } catch { }
                try
                {
                    BeginInvoke((MethodInvoker)delegate { FillPanel(rows); });
                }
                catch { }
            });
            t.IsBackground = true;
            t.Start();
        }

        void FillPanel(List<string[]> rows)
        {
            rtb.Clear();
            DrawHeader();
            if (rows == null)
            {
                AddRtf(rtb, "System info unavailable\n", Gray, false);
                return;
            }
            // More drives mean more rows: shrink the text until every row fits the panel,
            // and only fall back to a scroll bar if even the smallest size is too big
            int lines = rows.Count + 2 + (haveLogo ? 0 : 2);
            float[] sizes = { 10f, 9f, 8.25f, 7.5f };
            float pick = sizes[sizes.Length - 1];
            foreach (float sz in sizes)
            {
                using (Font f = new Font("Consolas", sz)) { if (lines * f.Height <= rtb.ClientSize.Height) { pick = sz; break; } }
            }
            bool fits;
            using (Font f = new Font("Consolas", pick)) { fits = lines * f.Height <= rtb.ClientSize.Height; }
            rtb.ScrollBars = fits ? RichTextBoxScrollBars.None : RichTextBoxScrollBars.Vertical;
            if (rtb.Font.Size != pick)
            {
                rtb.Font = new Font("Consolas", pick);
                rtb.Clear();
                DrawHeader();
            }

            string title = Environment.UserName + "@" + Environment.MachineName;
            AddRtf(rtb, title + "\n", Accent, true);
            AddRtf(rtb, new string('-', title.Length) + "\n", Gray, false);
            foreach (string[] r in rows)
            {
                AddRtf(rtb, r[0].PadRight(10) + " ", Accent, true);
                AddRtf(rtb, r[1] + "\n", Ink, false);
            }
            rtb.SelectionStart = 0;
        }

        static ManagementBaseObject First(string query)
        {
            using (ManagementObjectSearcher s = new ManagementObjectSearcher(query))
            {
                foreach (ManagementBaseObject o in s.Get()) { return o; }
            }
            return null;
        }

        static List<string[]> GatherInfo()
        {
            List<string[]> rows = new List<string[]>();
            ManagementBaseObject os = First("SELECT * FROM Win32_OperatingSystem");
            ManagementBaseObject cs = First("SELECT * FROM Win32_ComputerSystem");
            ManagementBaseObject cpu = First("SELECT * FROM Win32_Processor");

            string gpu = "";
            using (ManagementObjectSearcher s = new ManagementObjectSearcher("SELECT * FROM Win32_VideoController"))
            {
                foreach (ManagementBaseObject o in s.Get())
                {
                    string n = Convert.ToString(o["Name"]);
                    if (n.Length == 0) continue;
                    string low = n.ToLowerInvariant();
                    if (low.Contains("remote") || low.Contains("basic display") || low.Contains("virtual") || low.Contains("mirage")) continue;
                    gpu += (gpu.Length > 0 ? ", " : "") + n;
                }
            }

            if (os != null)
            {
                rows.Add(new string[] { "OS", Convert.ToString(os["Caption"]).Trim() + " " + Convert.ToString(os["OSArchitecture"]) });
            }
            if (cs != null)
            {
                // Self-built PCs often keep the motherboard maker's placeholder text instead of a real name
                string maker = OemValue(Convert.ToString(cs["Manufacturer"]));
                string model = OemValue(Convert.ToString(cs["Model"]));
                string host = (maker == model ? maker : (maker + " " + model)).Trim();
                rows.Add(new string[] { "Host", host.Length > 0 ? host : "Custom-built PC" });
            }
            if (os != null)
            {
                rows.Add(new string[] { "Build", Convert.ToString(os["Version"]) });
                DateTime boot = ManagementDateTimeConverter.ToDateTime(Convert.ToString(os["LastBootUpTime"]));
                TimeSpan up = DateTime.Now - boot;
                rows.Add(new string[] { "Uptime", string.Format("{0}d {1}h {2}m", up.Days, up.Hours, up.Minutes) });
            }
            rows.Add(new string[] { "Runtime", ".NET " + Environment.Version.ToString() });
            rows.AddRange(DisplayInfo.Rows());
            if (cpu != null)
            {
                rows.Add(new string[] { "CPU", Convert.ToString(cpu["Name"]).Trim() + " (" + Convert.ToString(cpu["NumberOfLogicalProcessors"]) + " threads)" });
            }
            if (gpu.Length > 0) { rows.Add(new string[] { "GPU", gpu }); }
            if (os != null)
            {
                double total = Convert.ToDouble(os["TotalVisibleMemorySize"]) / 1048576.0;
                double free = Convert.ToDouble(os["FreePhysicalMemory"]) / 1048576.0;
                rows.Add(new string[] { "Memory", string.Format(CultureInfo.InvariantCulture, "{0:0.0} GiB / {1:0.0} GiB", total - free, total) });
            }
            rows.AddRange(DiskRows());
            rows.Add(new string[] { "Processes", Process.GetProcesses().Length.ToString() });
            return rows;
        }

        // One row per storage drive: internal drives, USB drives and memory cards, and discs.
        // Network drives are left out (a disconnected one can stall the lookup), and so are
        // card readers and disc drives with nothing in them (they report no size).
        static List<string[]> DiskRows()
        {
            List<string[]> rows = new List<string[]>();
            List<ManagementBaseObject> disks = new List<ManagementBaseObject>();
            using (ManagementObjectSearcher s = new ManagementObjectSearcher(
                "SELECT DeviceID, DriveType, Size, FreeSpace FROM Win32_LogicalDisk WHERE DriveType=2 OR DriveType=3 OR DriveType=5 OR DriveType=6"))
            {
                foreach (ManagementBaseObject o in s.Get()) { disks.Add(o); }
            }
            disks.Sort(delegate(ManagementBaseObject a, ManagementBaseObject b)
            {
                return string.Compare(Convert.ToString(a["DeviceID"]), Convert.ToString(b["DeviceID"]), StringComparison.OrdinalIgnoreCase);
            });
            foreach (ManagementBaseObject d in disks)
            {
                if (d["Size"] == null) { continue; }
                double size = Convert.ToDouble(d["Size"]) / 1073741824.0;
                if (size <= 0) { continue; }
                double fr = d["FreeSpace"] == null ? 0 : Convert.ToDouble(d["FreeSpace"]) / 1073741824.0;
                int type = Convert.ToInt32(d["DriveType"]);
                string kind = type == 2 ? "  (removable)" : type == 5 ? "  (disc)" : type == 6 ? "  (RAM disk)" : "";
                string fmt = size < 10 ? "{0:0.0} GB / {1:0.0} GB" : "{0:0} GB / {1:0} GB";
                rows.Add(new string[] {
                    "Disk (" + Convert.ToString(d["DeviceID"]) + ")",
                    string.Format(CultureInfo.InvariantCulture, fmt, size - fr, size) + kind });
            }
            return rows;
        }

        // ------------------------------------------------------------ fake hacker terminal
        void AppendTerm(string line, Color c)
        {
            term.AddLine(line, c);
        }

        // Keeps a typed name safe to use in a file name
        static string CleanName(string v)
        {
            string t = (v ?? "").Trim();
            foreach (char c in Path.GetInvalidFileNameChars()) { t = t.Replace(c.ToString(), ""); }
            t = t.Trim().TrimEnd('.');
            if (t.Length > 30) { t = t.Substring(0, 30).Trim(); }
            return t;
        }

        // Returns "" for the placeholder text that motherboard makers leave in place of a real PC name
        static string OemValue(string v)
        {
            string t = (v ?? "").Trim();
            string[] placeholders = { "To Be Filled By O.E.M.", "System manufacturer", "System Product Name", "Default string", "O.E.M." };
            foreach (string p in placeholders)
            {
                if (string.Equals(t, p, StringComparison.OrdinalIgnoreCase)) { return ""; }
            }
            return t;
        }

        string Pick(string[] pool)
        {
            string s = pool[rnd.Next(pool.Length)];
            if (s == lastLine) { s = pool[rnd.Next(pool.Length)]; }
            lastLine = s;
            return s;
        }

        void MakeNextLines()
        {
            linesSinceWarn++;
            if (linesSinceWarn >= nextWarnAt)
            {
                linesSinceWarn = 0;
                nextWarnAt = rnd.Next(25, 55);
                int burst = rnd.Next(1, 4);
                for (int i = 0; i < burst; i++)
                {
                    pending.Enqueue(new TermLine(WarningLines[rnd.Next(WarningLines.Length)], TermRed));
                }
                return;
            }
            if (rnd.Next(100) < 55)
            {
                pending.Enqueue(new TermLine(prompt + Pick(OpsecCommands), TermGreen));
            }
            else
            {
                pending.Enqueue(new TermLine(Pick(HackerLines), TermGreen));
            }
        }

        void FeedTerminal()
        {
            if (pending.Count == 0) { MakeNextLines(); }
            TermLine l = pending.Dequeue();
            AppendTerm(l.Text, l.Color);
        }

        // ------------------------------------------------------------ running the job
        void OnButtonClick(object sender, EventArgs e)
        {
            if (!started)
            {
                reportName = CleanName(txtName.Text);
                if (reportName.Length == 0)
                {
                    lblStatus.ForeColor = Accent;
                    lblStatus.Text = "Type your name first. It goes in the report's file name.";
                    txtName.Focus();
                    return;
                }
                StartScan();
            }
            else { Close(); }
        }

        void StartScan()
        {
            started = true;
            btn.Text = "Cancel";
            AcceptButton = null;
            lblName.Visible = false;
            txtName.Visible = false;
            lblStatus.ForeColor = Ink;
            lblStatus.Text = "";
            lblIntro.Visible = false;
            pnlMode.Visible = false;
            pnlType.Visible = false;
            switches = (quick ? " -QuickScan" : "") + (skipDl ? " -SkipDownloads" : "");
            NextScanGif();
            nextGifAt = DateTime.Now.AddSeconds(20);
            term.Visible = true;
            AppendTerm("LARPSCANMAX HACKER MODE v1.337 ENGAGED", TermGreen);
            AppendTerm("initializing...", TermGreen);
            sw.Start();

            try
            {
                workDir = Path.Combine(Path.GetTempPath(), "LarpScanMax_" + Guid.NewGuid().ToString("N"));
                Directory.CreateDirectory(workDir);

                // Work out which jobs to run. The network scan goes first (it is short).
                jobs.Clear();
                if (mode == 1)
                {
                    jobs.Add(MakeJob("net", "NetScan.ps1", false, 0, 100));
                }
                else if (mode == 0)
                {
                    jobs.Add(MakeJob("pc", "PcScan.ps1", true, 0, 100));
                }
                else
                {
                    double netSpan = quick ? 20 : 8;
                    jobs.Add(MakeJob("net", "NetScan.ps1", false, 0, netSpan));
                    jobs.Add(MakeJob("pc", "PcScan.ps1", true, netSpan, 100 - netSpan));
                }

                // Unpack the scripts this run needs
                foreach (Job j in jobs)
                {
                    using (Stream rs = Assembly.GetExecutingAssembly().GetManifestResourceStream(j.Resource))
                    using (FileStream f = File.Create(Path.Combine(workDir, j.Resource)))
                    {
                        rs.CopyTo(f);
                    }
                }

                jobIndex = 0;
                StartJob();
                timer.Start();
            }
            catch (Exception ex)
            {
                crashed = true;
                AppendTerm("!!! CONNECTION TO MAINFRAME LOST !!!", TermRed);
                lblStatus.Text = "Could not start the scan: " + ex.Message;
                btn.Text = "Close";
                uiFinal = true;
            }
        }

        Job MakeJob(string name, string resource, bool isPc, double baseValue, double span)
        {
            Job j = new Job();
            j.Name = name;
            j.Resource = resource;
            j.IsPc = isPc;
            j.Base = baseValue;
            j.Span = span;
            j.OutDir = Path.Combine(workDir, "out_" + name);
            Directory.CreateDirectory(j.OutDir);
            return j;
        }

        void StartJob()
        {
            Job j = jobs[jobIndex];
            jobDone = false;
            jobStarted = DateTime.Now;
            progressFile = Path.Combine(workDir, "progress_" + j.Name + ".txt");
            string scriptPath = Path.Combine(workDir, j.Resource);
            ProcessStartInfo psi = new ProcessStartInfo();
            psi.FileName = Path.Combine(Environment.SystemDirectory, @"WindowsPowerShell\v1.0\powershell.exe");
            psi.Arguments = "-NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File \"" + scriptPath +
                "\" -ProgressFile \"" + progressFile + "\" -OutDir \"" + j.OutDir + "\"" + (j.IsPc ? switches : "");
            psi.UseShellExecute = false;
            psi.CreateNoWindow = true;
            worker = Process.Start(psi);
            AppendTerm(j.IsPc ? "loading module: pc_health + malware_hunter" : "loading module: lan_recon + router_probe", TermGreen);
        }

        // Joins the reports from each job into one file on the Desktop
        string CombineReports()
        {
            string desktop = Environment.GetFolderPath(Environment.SpecialFolder.DesktopDirectory);
            // Short name: "<name> - <scan type>.txt", for example "Sam - Quick.txt" or "Sam - Net + Full.txt"
            string pcType = quick ? "Quick" : "Full";
            string kind = mode == 1 ? "Net" : (mode == 0 ? pcType : "Net + " + pcType);
            string baseName = (reportName.Length > 0 ? reportName : Environment.MachineName) + " - " + kind;
            string path = Path.Combine(desktop, baseName + ".txt");
            for (int n = 2; File.Exists(path); n++) { path = Path.Combine(desktop, baseName + " (" + n + ").txt"); }

            List<string> bodies = new List<string>();
            List<string> verdicts = new List<string>();
            foreach (Job j in jobs)
            {
                string[] files = Directory.GetFiles(j.OutDir, "*.txt");
                if (files.Length == 0) { throw new Exception("The " + j.Name + " scan did not produce a report."); }
                string text = File.ReadAllText(files[0]);
                bodies.Add(text);
                foreach (string line in text.Split('\n'))
                {
                    string t = line.Trim();
                    if (t.StartsWith("MALWARE SCAN:") || t.StartsWith("NETWORK SCAN:"))
                    {
                        if (!verdicts.Contains(t)) { verdicts.Add(t); }
                    }
                }
            }

            string nl = "\r\n";
            System.Text.StringBuilder sb = new System.Text.StringBuilder();
            sb.Append("LARPSCANMAX v" + Program.Version + " - FULL REPORT" + nl);
            if (reportName.Length > 0) { sb.Append("Name     : " + reportName + nl); }
            sb.Append("Computer : " + Environment.MachineName + nl);
            sb.Append("Scan time: " + DateTime.Now.ToString("yyyy-MM-dd HH:mm") + nl);
            sb.Append("Scans run: " + (mode == 0 ? "PC health" : (mode == 1 ? "Home network" : "PC health + Home network")) + nl + nl);
            foreach (string v in verdicts) { sb.Append(v + nl); }
            for (int i = 0; i < bodies.Count; i++)
            {
                sb.Append(nl + new string('#', 72) + nl);
                sb.Append(bodies[i].Replace("\r\n", "\n").Replace("\n", nl));
                sb.Append(nl);
            }
            File.WriteAllText(path, sb.ToString(), new System.Text.UTF8Encoding(false));
            return path;
        }

        void OnTick(object sender, EventArgs e)
        {
            if (uiFinal)
            {
                if (hasCloseAt && DateTime.Now >= closeAt) { Close(); }
                return;
            }

            if (!successShown && DateTime.Now >= nextGifAt) { NextScanGif(); nextGifAt = DateTime.Now.AddSeconds(20); }
            Job cur = jobs[jobIndex];
            bool exited = false;
            try { exited = worker.HasExited; } catch { }

            try
            {
                if (File.Exists(progressFile))
                {
                    string raw;
                    using (FileStream fs = new FileStream(progressFile, FileMode.Open, FileAccess.Read, FileShare.ReadWrite))
                    using (StreamReader sr = new StreamReader(fs))
                    {
                        raw = sr.ReadToEnd();
                    }
                    string[] parts = raw.Split('|');
                    if (parts.Length >= 2)
                    {
                        if (parts[1] == "DONE") { jobDone = true; target = cur.Base + cur.Span; }
                        else
                        {
                            double v;
                            if (double.TryParse(parts[0], NumberStyles.Float, CultureInfo.InvariantCulture, out v))
                            {
                                double t = cur.Base + v * cur.Span / 100.0;
                                if (t > target) { target = t; }
                            }
                        }
                    }
                }
            }
            catch { }

            // a job finished: start the next one, or write the combined report
            if (jobDone && exited)
            {
                if (jobIndex + 1 < jobs.Count)
                {
                    jobIndex++;
                    try { StartJob(); }
                    catch { crashed = true; }
                }
                else if (!done)
                {
                    try
                    {
                        reportPath = CombineReports();
                        done = true;
                        target = 100.0;
                    }
                    catch (Exception ex)
                    {
                        crashed = true;
                        lblStatus.Text = "Could not write the report: " + ex.Message;
                    }
                }
            }
            else if (exited && !jobDone) { crashed = true; }

            // ease the bar toward the target so it moves smoothly
            shown += (target - shown) * 0.15;
            if (Math.Abs(target - shown) < 0.05) { shown = target; }
            int val = (int)Math.Max(0, Math.Min(1000, shown * 10));
            bar.Value = val;
            lblPct.Text = Math.Max(1, (int)Math.Floor(shown)).ToString() + "%";
            if (!successShown && !crashed && shown >= 95.0) { successShown = true; ShowGif("success.gif"); }
            lblElapsed.Text = "Elapsed    " + sw.Elapsed.ToString(@"hh\:mm\:ss");

            if (crashed)
            {
                ShowGif("scan_surprised.gif");
                AppendTerm("!!! CONNECTION TO MAINFRAME LOST !!!", TermRed);
                if (lblStatus.Text.Length == 0) { lblStatus.Text = "The scan stopped unexpectedly. Please close this window and run it again."; }
                btn.Text = "Close";
                uiFinal = true;
            }
            else if (done && shown >= 99.9)
            {
                lblPct.Text = "100%";
                if (!successShown) { successShown = true; ShowGif("success.gif"); }
                AppendTerm("ACCESS GRANTED", TermGreen);
                AppendTerm("MAINFRAME SECURED. REPORT DROPPED ON YOUR DESKTOP.", TermGreen);
                lblStatus.Text = "Done! The report is on your Desktop. Please send that file back. Closing in a few seconds.";
                hasCloseAt = true;
                closeAt = DateTime.Now.AddSeconds(10);
                btn.Text = "Close";
                uiFinal = true;
            }
            else
            {
                FeedTerminal();
            }
        }

        // ------------------------------------------------------------ closing / cancel
        void OnFormClosing(object sender, FormClosingEventArgs e)
        {
            bool running = started && !uiFinal;
            if (running)
            {
                DialogResult r = MessageBox.Show("Stop the scan? No report will be created.", "LarpScanMax",
                    MessageBoxButtons.YesNo, MessageBoxIcon.Question);
                if (r != DialogResult.Yes) { e.Cancel = true; return; }
            }
        }

        void OnFormClosed(object sender, FormClosedEventArgs e)
        {
            timer.Stop();
            if (started) { StopWorker(); }
            try { if (workDir != null && Directory.Exists(workDir)) { Directory.Delete(workDir, true); } } catch { }
        }

        void StopWorker()
        {
            try
            {
                if (worker != null && !worker.HasExited)
                {
                    ProcessStartInfo k = new ProcessStartInfo("taskkill.exe", "/PID " + worker.Id + " /T /F");
                    k.CreateNoWindow = true;
                    k.UseShellExecute = false;
                    Process p = Process.Start(k);
                    if (p != null) { p.WaitForExit(5000); }

                    // also stop a Defender scan that may still be running
                    ProcessStartInfo m = new ProcessStartInfo(
                        Path.Combine(Environment.SystemDirectory, @"WindowsPowerShell\v1.0\powershell.exe"),
                        "-NoProfile -WindowStyle Hidden -Command Stop-MpScan");
                    m.CreateNoWindow = true;
                    m.UseShellExecute = false;
                    Process.Start(m);
                }
            }
            catch { }
        }
    }

    // Reads each monitor's real resolution, refresh rate and name straight from Windows.
    // Screen.Bounds is not used for this: the app is not DPI-aware, so with display scaling
    // on (say 125%) Windows hands it a scaled-down size, e.g. 2048x1152 for a 2560x1440 screen.
    // The display configuration API reports the true pixel size no matter the scaling.
    static class DisplayInfo
    {
        [StructLayout(LayoutKind.Sequential)]
        struct LUID { public uint Low; public int High; }

        [StructLayout(LayoutKind.Sequential)]
        struct PathSourceInfo { public LUID AdapterId; public uint Id; public uint ModeInfoIdx; public uint StatusFlags; }

        [StructLayout(LayoutKind.Sequential)]
        struct PathTargetInfo
        {
            public LUID AdapterId; public uint Id; public uint ModeInfoIdx; public uint OutputTechnology;
            public uint Rotation; public uint Scaling; public uint RefreshNum; public uint RefreshDen;
            public uint ScanLineOrdering; public int TargetAvailable; public uint StatusFlags;
        }

        [StructLayout(LayoutKind.Sequential)]
        struct PathInfo { public PathSourceInfo Source; public PathTargetInfo Target; public uint Flags; }

        // DISPLAYCONFIG_MODE_INFO is 64 bytes; for a source mode the union holds
        // width, height, pixel format, then the top-left position on the desktop.
        [StructLayout(LayoutKind.Explicit, Size = 64)]
        struct ModeInfo
        {
            [FieldOffset(0)] public uint InfoType;
            [FieldOffset(4)] public uint Id;
            [FieldOffset(8)] public LUID AdapterId;
            [FieldOffset(16)] public uint Width;
            [FieldOffset(20)] public uint Height;
            [FieldOffset(24)] public uint PixelFormat;
            [FieldOffset(28)] public int X;
            [FieldOffset(32)] public int Y;
        }

        [StructLayout(LayoutKind.Sequential)]
        struct InfoHeader { public uint Type; public uint Size; public LUID AdapterId; public uint Id; }

        [StructLayout(LayoutKind.Sequential, CharSet = CharSet.Unicode)]
        struct TargetDeviceName
        {
            public InfoHeader Header;
            public uint Flags;
            public uint OutputTechnology;
            public ushort EdidManufactureId;
            public ushort EdidProductCodeId;
            public uint ConnectorInstance;
            [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 64)] public string FriendlyName;
            [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 128)] public string DevicePath;
        }

        const uint QDC_ONLY_ACTIVE_PATHS = 2;
        const uint MODE_SOURCE = 1;
        const uint GET_TARGET_NAME = 2;
        const uint TECH_INTERNAL = 0x80000000;
        const uint TECH_DISPLAYPORT_EMBEDDED = 11;
        const uint TECH_UDI_EMBEDDED = 13;

        [DllImport("user32.dll")]
        static extern int GetDisplayConfigBufferSizes(uint flags, out uint numPaths, out uint numModes);

        [DllImport("user32.dll")]
        static extern int QueryDisplayConfig(uint flags, ref uint numPaths, [Out] PathInfo[] paths,
            ref uint numModes, [Out] ModeInfo[] modes, IntPtr topologyId);

        [DllImport("user32.dll")]
        static extern int DisplayConfigGetDeviceInfo(ref TargetDeviceName request);

        class Mon { public string Name; public uint W; public uint H; public int Hz; public int X; public int Y; }

        public static List<string[]> Rows()
        {
            List<string[]> rows = new List<string[]>();
            List<Mon> mons = null;
            try { mons = Query(); } catch { mons = null; }

            if (mons == null || mons.Count == 0)
            {
                // Fallback: the old way (may show a scaled size when display scaling is on)
                Rectangle scr = Screen.PrimaryScreen.Bounds;
                rows.Add(new string[] { "Display", scr.Width + "x" + scr.Height });
                return rows;
            }

            // Main monitor (the one at the top-left of the desktop) first, then left to right
            mons.Sort(delegate(Mon a, Mon b)
            {
                bool pa = a.X == 0 && a.Y == 0, pb = b.X == 0 && b.Y == 0;
                if (pa != pb) { return pa ? -1 : 1; }
                return a.X != b.X ? a.X.CompareTo(b.X) : a.Y.CompareTo(b.Y);
            });

            for (int i = 0; i < mons.Count; i++)
            {
                Mon m = mons[i];
                string label = mons.Count == 1 ? "Display" : "Display " + (i + 1);
                string val = m.Name + "  " + m.W + "x" + m.H + (m.Hz > 0 ? " @ " + m.Hz + " Hz" : "");
                if (mons.Count > 1 && i == 0 && m.X == 0 && m.Y == 0) { val += "  (main)"; }
                rows.Add(new string[] { label, val });
            }
            return rows;
        }

        static List<Mon> Query()
        {
            uint np, nm;
            if (GetDisplayConfigBufferSizes(QDC_ONLY_ACTIVE_PATHS, out np, out nm) != 0) { return null; }
            PathInfo[] paths = new PathInfo[np];
            ModeInfo[] modes = new ModeInfo[nm];
            if (QueryDisplayConfig(QDC_ONLY_ACTIVE_PATHS, ref np, paths, ref nm, modes, IntPtr.Zero) != 0) { return null; }

            List<Mon> list = new List<Mon>();
            for (int i = 0; i < np; i++)
            {
                PathInfo p = paths[i];
                uint mi = p.Source.ModeInfoIdx;
                if (mi >= nm || modes[mi].InfoType != MODE_SOURCE) { continue; }

                Mon m = new Mon();
                m.W = modes[mi].Width;
                m.H = modes[mi].Height;
                m.X = modes[mi].X;
                m.Y = modes[mi].Y;
                if (p.Target.RefreshDen != 0)
                {
                    m.Hz = (int)Math.Round((double)p.Target.RefreshNum / p.Target.RefreshDen);
                }
                m.Name = TargetName(p.Target);
                list.Add(m);
            }
            return list;
        }

        static string TargetName(PathTargetInfo t)
        {
            TargetDeviceName req = new TargetDeviceName();
            req.Header.Type = GET_TARGET_NAME;
            req.Header.Size = (uint)Marshal.SizeOf(typeof(TargetDeviceName));
            req.Header.AdapterId = t.AdapterId;
            req.Header.Id = t.Id;
            string name = "";
            uint tech = t.OutputTechnology;
            if (DisplayConfigGetDeviceInfo(ref req) == 0)
            {
                name = (req.FriendlyName ?? "").Trim();
                tech = req.OutputTechnology;
                if (name.Length == 0 && req.EdidManufactureId != 0)
                {
                    name = EdidMaker(req.EdidManufactureId) + " monitor";
                }
            }
            if (name.Length == 0)
            {
                bool builtIn = tech == TECH_INTERNAL || tech == TECH_DISPLAYPORT_EMBEDDED || tech == TECH_UDI_EMBEDDED;
                name = builtIn ? "Built-in screen" : "Monitor";
            }
            return name;
        }

        // The EDID maker code is three letters packed into 5 bits each, stored big-endian
        static string EdidMaker(ushort raw)
        {
            int v = ((raw & 0xFF) << 8) | (raw >> 8);
            char a = (char)('A' - 1 + ((v >> 10) & 0x1F));
            char b = (char)('A' - 1 + ((v >> 5) & 0x1F));
            char c = (char)('A' - 1 + (v & 0x1F));
            string s = new string(new char[] { a, b, c });
            foreach (char ch in s) { if (ch < 'A' || ch > 'Z') { return "Unknown"; } }
            return s;
        }
    }
}
