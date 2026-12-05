import hashlib,json,pathlib,subprocess,sys,tempfile,unittest
from importlib.metadata import version
from tokenizers import Tokenizer,models,pre_tokenizers
ROOT=pathlib.Path(__file__).resolve().parents[2]
def sha(p):return hashlib.sha256(p.read_bytes()).hexdigest()
class PerModelTokenizerTest(unittest.TestCase):
 def setUp(self):
  self.root=pathlib.Path(tempfile.mkdtemp(prefix='dictionary-native-token-test-'))
  a=Tokenizer(models.WordLevel({'[UNK]':0,'hello':1},unk_token='[UNK]'));a.pre_tokenizer=pre_tokenizers.WhitespaceSplit();a.save(str(self.root/'aligned-tokenizer.json'))
  b=Tokenizer(models.BPE(vocab={c:i for i,c in enumerate(['[UNK]']+[chr(n)for n in range(32,127)])},merges=[],unk_token='[UNK]'));b.pre_tokenizer=pre_tokenizers.WhitespaceSplit();b.save(str(self.root/'b.json'))
  template="{% for m in messages %}<|im_start|>{{m.role}}\n{{m.content|trim}}<|im_end|>\n{% endfor %}<|im_start|>assistant\n<think>\n\n</think>\n\n{% set boundary = 0 %}";(self.root/'native.jinja').write_text(template)
  base={'manifest_sha256':'m','weights_sha256':'w','runtime_version':'synthetic','runtime_template_sha256':'r','template_file':'native.jinja','native_template_sha256':sha(self.root/'native.jinja')}
  self.manifest={'version':'synthetic-only','tokenizer_sha256':sha(self.root/'aligned-tokenizer.json'),'packages':{p:version(p)for p in ['tokenizers','gguf','Jinja2']},'models':{'A':dict(base),'B':{**base,'tokenizer_file':'b.json','tokenizer_sha256':sha(self.root/'b.json')}}}
  (self.root/'manifest.json').write_text(json.dumps(self.manifest))
 def run_check(self):
  requests=[]
  for name in ['A','B']:
   pin=self.manifest['models'][name];body={'model':name,'messages':[{'role':'system','content':'policy'},{'role':'user','content':'hello'}],'options':{'num_ctx':8192,'num_predict':1024},'think':False}
   requests.append({'body':body,'serialized':json.dumps(body),'pin':{k:pin[k]for k in ['manifest_sha256','weights_sha256','runtime_version','runtime_template_sha256']}})
  return subprocess.run([sys.executable,str(ROOT/'scripts/context_tokens.py'),'measure','--assets',str(self.root)],input=json.dumps({'requests':requests})+'\n',text=True,capture_output=True)
 def test_model_specific_tokenizer_and_legacy_fallback(self):
  r=self.run_check();self.assertEqual(r.returncode,0,r.stdout+r.stderr);d=json.loads(r.stdout);a,b=d['models'];self.assertNotEqual(a['native_prompt_tokens'],b['native_prompt_tokens']);self.assertEqual(a['tokenizer_sha256'],sha(self.root/'aligned-tokenizer.json'));self.assertEqual(b['tokenizer_sha256'],sha(self.root/'b.json'))
 def test_tampered_model_tokenizer_refuses_without_fallback(self):
  (self.root/'b.json').write_text('{}');self.assertNotEqual(self.run_check().returncode,0)
 def test_missing_model_tokenizer_refuses(self):
  self.manifest['models']['B']['tokenizer_file']='absent.json';(self.root/'manifest.json').write_text(json.dumps(self.manifest));self.assertNotEqual(self.run_check().returncode,0)
if __name__=='__main__':unittest.main()
