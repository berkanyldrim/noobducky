// Package mail writes and sends the account e-mails, in Turkish as the app is.
package mail

import (
	"bytes"
	"context"
	"crypto/rand"
	"crypto/tls"
	_ "embed"
	"errors"
	"fmt"
	"html/template"
	"mime"
	"net"
	"net/smtp"
	"strings"
	"time"
)

type Mail struct {
	To, Subject string
	Hello       string
	Text        string
	Code        string // shown large, may be empty
	After       string
}

type Sender interface {
	Send(ctx context.Context, m Mail) error
}

const ignore = "Bunu sen istemediysen bu e-postayı yok say, hesabında bir şey değişmez."

// SignUp brings the code that opens a new account.
func SignUp(to, code string, valid time.Duration) Mail {
	return Mail{To: to, Subject: "Noob Ducky kayıt kodun", Hello: "Çiftliğe hoş geldin!",
		Text: "Hesabını açmak için bu kodu oyuna yaz:", Code: code,
		After: fmt.Sprintf("Kod %d dakika geçerli. Kaydı sen istemediysen bu e-postayı yok say, hesap açılmaz.", int(valid.Minutes()))}
}

// Known answers a sign-up for an address that has an account: only its owner
// learns that it has one.
func Known(to, name string) Mail {
	return Mail{To: to, Subject: "Noob Ducky hesabın zaten var", Hello: "Merhaba " + name + "!",
		Text: "Bu adresle yeni bir hesap açılmak istendi ama zaten bir hesabın var. Oyunda giriş yapabilir, şifreni unuttuysan \"Şifremi unuttum\" diyebilirsin.", After: ignore}
}

// Reset brings the code that sets a new password.
func Reset(to, name, code string, valid time.Duration) Mail {
	return Mail{To: to, Subject: "Noob Ducky şifre yenileme kodun", Hello: "Merhaba " + name + "!",
		Text: "Yeni şifre belirlemek için bu kodu oyuna yaz:", Code: code,
		After: fmt.Sprintf("Kod %d dakika geçerli. %s", int(valid.Minutes()), ignore)}
}

// PasswordChanged tells the owner, who may not be the one who changed it.
func PasswordChanged(to, name string) Mail {
	return Mail{To: to, Subject: "Noob Ducky şifren değişti", Hello: "Merhaba " + name + "!",
		Text:  "Hesabının şifresi az önce değişti ve diğer cihazlardaki oturumlar kapandı.",
		After: "Bunu sen yapmadıysan oyunda \"Şifremi unuttum\" diyerek hemen yeni bir şifre belirle."}
}

// Deleted confirms that an account is gone.
func Deleted(to, name string) Mail {
	return Mail{To: to, Subject: "Noob Ducky hesabın silindi", Hello: "Hoşça kal " + name + "!",
		Text:  "Hesabın ve ona ait her şey silindi: profilin, puanların, eşyaların.",
		After: "İstersen aynı adresle yeni bir hesap açabilirsin."}
}

// Reported tells the operator that a chat waits to be judged.
func Reported(to string, report int64, by, about string) Mail {
	return Mail{To: to, Subject: fmt.Sprintf("Noob Ducky sohbet şikâyeti #%d", report), Hello: "Yeni bir sohbet şikâyeti var.",
		Text:  fmt.Sprintf("%s, %s adlı oyuncuyu şikâyet etti. Yazışma veritabanında, reports tablosunun %d numaralı satırında.", by, about, report),
		After: "Ne yapılacağı docs/DESIGN.md içinde, \"Şikâyetler\" başlığında."}
}

const footer = "Bu e-postayı Noob Ducky hesabınla ilgili olduğu için aldın. Noob Ducky sana hiçbir zaman şifreni veya kodunu sormaz."

func (m Mail) plain() string {
	parts := []string{m.Hello, m.Text}
	if m.Code != "" {
		parts = append(parts, "    "+m.Code)
	}
	return strings.Join(append(parts, m.After, "Noob Ducky", footer), "\n\n") + "\n"
}

//go:embed mail.html
var page string

var layout = template.Must(template.New("mail").Parse(page))

func (m Mail) html() (string, error) {
	var b bytes.Buffer
	err := layout.Execute(&b, struct {
		Mail
		Footer string
	}{m, footer})
	return b.String(), err
}

// SMTP sends through an SMTP server, over STARTTLS when it offers it.
type SMTP struct {
	Addr           string // host:port
	From           string // "Noob Ducky <no-reply@example.com>"
	User, Password string // no login without User
}

const timeout = 30 * time.Second // for a whole delivery

func (s SMTP) Send(ctx context.Context, m Mail) error {
	host, _, err := net.SplitHostPort(s.Addr)
	if err != nil {
		return fmt.Errorf("mail: address %q: %w", s.Addr, err)
	}
	page, err := m.html()
	if err != nil {
		return err
	}
	boundary := "chicken-" + rand.Text()
	msg := strings.Join([]string{
		"From: " + s.From,
		"To: " + m.To,
		"Subject: " + mime.QEncoding.Encode("utf-8", m.Subject),
		"Date: " + time.Now().Format(time.RFC1123Z),
		"Message-ID: <" + rand.Text() + "@" + host + ">",
		"MIME-Version: 1.0",
		"Content-Type: multipart/alternative; boundary=" + boundary,
		"",
		"--" + boundary,
		"Content-Type: text/plain; charset=utf-8",
		"Content-Transfer-Encoding: 8bit",
		"",
		m.plain(),
		"--" + boundary,
		"Content-Type: text/html; charset=utf-8",
		"Content-Transfer-Encoding: 8bit",
		"",
		page,
		"--" + boundary + "--",
		"",
	}, "\n")
	if err := s.deliver(ctx, host, m.To, []byte(strings.ReplaceAll(msg, "\n", "\r\n"))); err != nil {
		return fmt.Errorf("mail: %w", err)
	}
	return nil
}

// deliver is smtp.SendMail with a time limit, which that does not take.
func (s SMTP) deliver(ctx context.Context, host, to string, msg []byte) error {
	ctx, cancel := context.WithTimeout(ctx, timeout)
	defer cancel()
	conn, err := (&net.Dialer{}).DialContext(ctx, "tcp", s.Addr)
	if err != nil {
		return err
	}
	defer conn.Close()
	end, _ := ctx.Deadline()
	conn.SetDeadline(end)
	c, err := smtp.NewClient(conn, host)
	if err != nil {
		return err
	}
	if ok, _ := c.Extension("STARTTLS"); ok {
		if err := c.StartTLS(&tls.Config{ServerName: host}); err != nil {
			return err
		}
	}
	if s.User != "" {
		if ok, _ := c.Extension("AUTH"); !ok {
			return errors.New("the server takes no login")
		}
		// PlainAuth itself refuses to send the password without TLS.
		if err := c.Auth(smtp.PlainAuth("", s.User, s.Password, host)); err != nil {
			return err
		}
	}
	from := s.From
	if i := strings.LastIndex(from, "<"); i >= 0 {
		from = strings.TrimSuffix(from[i+1:], ">")
	}
	if err := c.Mail(from); err != nil {
		return err
	}
	if err := c.Rcpt(to); err != nil {
		return err
	}
	w, err := c.Data()
	if err != nil {
		return err
	}
	if _, err := w.Write(msg); err != nil {
		return err
	}
	if err := w.Close(); err != nil {
		return err
	}
	return c.Quit()
}
