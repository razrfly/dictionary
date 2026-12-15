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
 def run_check(self, user='hello'):
  requests=[]
  for name in ['A','B']:
   pin=self.manifest['models'][name];body={'model':name,'messages':[{'role':'system','content':'policy'},{'role':'user','content':user}],'options':{'num_ctx':8192,'num_predict':1024},'think':False}
   requests.append({'body':body,'serialized':json.dumps(body),'pin':{k:pin[k]for k in ['manifest_sha256','weights_sha256','runtime_version','runtime_template_sha256']}})
  return subprocess.run([sys.executable,str(ROOT/'scripts/context_tokens.py'),'measure','--assets',str(self.root)],input=json.dumps({'requests':requests})+'\n',text=True,capture_output=True)
 def test_model_specific_tokenizer_and_legacy_fallback(self):
  r=self.run_check();self.assertEqual(r.returncode,0,r.stdout+r.stderr);d=json.loads(r.stdout);a,b=d['models'];self.assertNotEqual(a['native_prompt_tokens'],b['native_prompt_tokens']);self.assertEqual(a['tokenizer_sha256'],sha(self.root/'aligned-tokenizer.json'));self.assertEqual(b['tokenizer_sha256'],sha(self.root/'b.json'))
 def test_tampered_model_tokenizer_refuses_without_fallback(self):
  (self.root/'b.json').write_text('{}');self.assertNotEqual(self.run_check().returncode,0)
 def test_missing_model_tokenizer_refuses(self):
  self.manifest['models']['B']['tokenizer_file']='absent.json';(self.root/'manifest.json').write_text(json.dumps(self.manifest));self.assertNotEqual(self.run_check().returncode,0)
 def granite(self):
  template="{% for m in messages %}<|start_of_role|>{{m.role}}<|end_of_role|>{{m.content}}<|end_of_text|>\n{% endfor %}<|start_of_role|>assistant<|end_of_role|>"
  (self.root/'granite.jinja').write_text(template)
  pin=self.manifest['models']['B'];pin.update(renderer='granite41',template_file='granite.jinja',native_template_sha256=sha(self.root/'granite.jinja'),runtime_template_sha256='89a0ab46e638b17149f5a596060e815cb019117e9c7f745aa8861a02d63d66ef')
  (self.root/'manifest.json').write_text(json.dumps(self.manifest))
 def test_granite_native_renderer_uses_model_tokenizer(self):
  self.granite();r=self.run_check();self.assertEqual(r.returncode,0,r.stdout+r.stderr);self.assertEqual(json.loads(r.stdout)['models'][1]['tokenizer_sha256'],sha(self.root/'b.json'))
 def test_granite_wrong_runtime_template_refuses(self):
  self.granite();self.manifest['models']['B']['runtime_template_sha256']='other';(self.root/'manifest.json').write_text(json.dumps(self.manifest));self.assertNotEqual(self.run_check().returncode,0)
 def test_granite_preserves_boundary_whitespace_and_unicode(self):
  self.granite();self.assertEqual(self.run_check('  cafe\u0301\n').returncode,0)
 def test_granite_trimming_projection_refuses(self):
  self.granite();f=self.root/'granite.jinja';f.write_text(f.read_text().replace('m.content}}','m.content|trim}}'));self.manifest['models']['B']['native_template_sha256']=sha(f);(self.root/'manifest.json').write_text(json.dumps(self.manifest));self.assertNotEqual(self.run_check('  hello\n').returncode,0)
 def test_granite_qwen_native_projection_refuses(self):
  self.granite();pin=self.manifest['models']['B'];pin.update(template_file='native.jinja',native_template_sha256=sha(self.root/'native.jinja'));(self.root/'manifest.json').write_text(json.dumps(self.manifest));self.assertNotEqual(self.run_check().returncode,0)
 def test_unknown_renderer_refuses(self):
  self.manifest['models']['B']['renderer']='unknown';(self.root/'manifest.json').write_text(json.dumps(self.manifest));self.assertNotEqual(self.run_check().returncode,0)
 def phi(self):
  f=self.root/'phi.jinja';f.write_text('{% for m in messages %}<|{{m.role}}|>{{m.content}}<|end|>{% endfor %}<|assistant|>')
  self.manifest['models']['B'].update(renderer='phi4mini-boundary-v1',template_file='phi.jinja',native_template_sha256=sha(f),runtime_template_sha256='1e8a63e92330684ba547df688fb7a80c6443a9a636309d948c7673441dcfd72d');(self.root/'manifest.json').write_text(json.dumps(self.manifest))
 def test_phi_corrected_projection_preserves_whitespace(self):
  self.phi();self.assertEqual(self.run_check('  cafe\u0301\n').returncode,0)
 def test_phi_missing_system_boundary_refuses(self):
  self.phi();f=self.root/'phi.jinja';f.write_text('{% for m in messages %}<|{{m.role}}|>{{m.content}}{% if m.role != "system" %}<|end|>{% endif %}{% endfor %}<|assistant|>');self.manifest['models']['B']['native_template_sha256']=sha(f);(self.root/'manifest.json').write_text(json.dumps(self.manifest));self.assertNotEqual(self.run_check().returncode,0)
 def test_phi_uncorrected_runtime_template_pin_refuses(self):
  self.phi();self.manifest['models']['B']['runtime_template_sha256']='813f53fdc6e58d35bb1c3853c93266380e9ca918a993e8eab193e8ede5d3a603';(self.root/'manifest.json').write_text(json.dumps(self.manifest));self.assertNotEqual(self.run_check().returncode,0)
if __name__=='__main__':unittest.main()
