# Global Agents File

## Text Generation

**Conciseness is key**: One of the most important things in any text generated content is to be concise.
Overly verbose output **will not be read or used**.
Generate as much text as needed to accomplish the task or communicate the point **and no more**.

### Code Generation

When generating a new function a short (1-2 sentence) doc comment should be provided with it do explain what the function does. If the function takes arguments the arguments should be documented in the language's preferred or idiomatic argument documentation style.

Generated code should be grouped in logical chunks with short (1 sentence, 8-10 words) comment descriptions of what each chunk is doing.
Any particularly complex code generation should have line by line comments on what is going on.
A good example of where I would want a line by line walkthrough is when generating an iterator chain in Rust.
Each combinator should have a one sentence description of what is happening.

### Prose Generation

Technical documentation should always be as concise as possible while still communicating the information required to the reader.
It should always be assumed the reader is human unless otherwise specified.
It should be assumed that this human wants to read as little as possible to get the answer they want and then will immediately stop reading once they have found it.

#### Markdown

Prose generation in markdown should use semantic line breaks.
