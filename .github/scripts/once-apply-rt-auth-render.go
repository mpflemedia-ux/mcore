package main
import (
 "bytes"
 "encoding/json"
 "fmt"
 "html/template"
 "os"
)
type D struct {
 Data map[string]interface{}
 ConfirmationURL string
 RedirectTo string
 Token string
}
func render(s string, d D) string {
 t, err := template.New("t").Parse(s)
 if err != nil { fmt.Fprintln(os.Stderr, "template parse failed"); os.Exit(1) }
 var b bytes.Buffer
 if err := t.Execute(&b, d); err != nil { fmt.Fprintln(os.Stderr, "template render failed"); os.Exit(1) }
 return b.String()
}
func main() {
 var in map[string]string
 if err := json.NewDecoder(os.Stdin).Decode(&in); err != nil { panic(err) }
 rt := "https://mpflemedia-ux.github.io/rt-connect/"
 mc := "https://mpflemedia.my/app/"
 for _, k := range []string{"confirmation", "recovery"} {
  old, nw := in[k+"_old"], in[k+"_new"]
  samples := []struct{ name string; d D; rt bool }{
   {"RT metadata", D{map[string]interface{}{"rt_registration": map[string]interface{}{"krtId":"sample"}}, "https://example.test/confirm", rt, "123456"}, true},
   {"RT cleared metadata", D{map[string]interface{}{}, "https://example.test/confirm", rt, "123456"}, k == "recovery"},
   {"M-Core", D{map[string]interface{}{"full_name":"Sample"}, "https://example.test/confirm", mc, "123456"}, false},
   {"M-Core nil data", D{nil, "https://example.test/confirm", mc, "123456"}, false},
  }
  for _, s := range samples {
   got, before := render(nw, s.d), render(old, s.d)
   isRT := bytes.Contains([]byte(got), []byte("<title>RT Connect</title>"))
   ok := isRT == s.rt
   if !s.rt && got != before { ok = false }
   if !ok { fmt.Println(k, s.name, "FAIL"); os.Exit(1) }
   fmt.Println(k, "-", s.name, "- PASS")
  }
 }
}
