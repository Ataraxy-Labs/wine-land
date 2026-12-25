// Opens a WinForms window, says what it sees, closes itself after a few seconds, exits with 7.
using System;
using System.Drawing;
using System.Runtime.InteropServices;
using System.Windows.Forms;

class W : Form
{
    [DllImport("user32.dll")] static extern bool IsWindowVisible(IntPtr h);
    Timer timer = new Timer();

    W()
    {
        Text = "land netfx window";
        ClientSize = new Size(320, 200);
        BackColor = Color.FromArgb(10, 120, 200);
        Controls.Add(new Button { Text = "OK", Location = new Point(20, 20) });
        Controls.Add(new Label { Text = "hello from wine-mono", Location = new Point(20, 60), AutoSize = true });
        Shown += (s, e) =>
        {
            Console.WriteLine("WINFORMS shown handle=0x{0:X} visible={1} client={2}x{3} controls={4}",
                Handle.ToInt64(), IsWindowVisible(Handle), ClientSize.Width, ClientSize.Height, Controls.Count);
            try
            {
                using (var bmp = new Bitmap(ClientSize.Width, ClientSize.Height))
                {
                    DrawToBitmap(bmp, new Rectangle(Point.Empty, ClientSize));
                    Color c = bmp.GetPixel(300, 180);
                    Console.WriteLine("WINFORMS pixel={0},{1},{2}", c.R, c.G, c.B);
                }
            }
            catch (Exception ex) { Console.WriteLine("WINFORMS pixel failed: " + ex.GetType().Name + ": " + ex.Message); }
            Console.Out.Flush();
            timer.Interval = 6000;
            timer.Tick += (a, b) => Close();
            timer.Start();
        };
    }

    [STAThread]
    static int Main()
    {
        try
        {
            Application.Run(new W());
            Console.WriteLine("WINFORMS closed");
            return 7;
        }
        catch (Exception ex)
        {
            Console.WriteLine("WINFORMS exception " + ex);
            return 1;
        }
    }
}
